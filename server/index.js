const http = require("http");
const crypto = require("crypto");
const WebSocket = require("ws");

const PORT = Number(process.env.PORT || 10000);
const MAX_CLIENTS = 500;
const MAX_ROOM_SIZE = 12;
const MAX_MESSAGE_BYTES = 4096;
const MAX_MESSAGES_PER_SECOND = 30;
const MAX_POSITION_STEP = 2.5;
const MAX_COORDINATE = 250;
const rooms = new Map();
const clients = new Map();

function cleanName(value) {
  if (typeof value !== "string") return "";
  return value.replace(/[^a-zA-Z0-9 _-]/g, "").trim().slice(0, 16);
}
function send(ws, data) {
  if (ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify(data));
}
function roomSummary(room) {
  return { code: room.code, private: room.private, count: room.players.size, capacity: MAX_ROOM_SIZE };
}
function publicRooms() {
  return [...rooms.values()].filter(r => !r.private).map(roomSummary);
}
function leaveRoom(client) {
  if (!client.room) return;
  const room = rooms.get(client.room);
  if (room) {
    room.players.delete(client.id);
    for (const peer of room.players.values()) send(peer.ws, { type: "player_left", id: client.id });
    if (room.players.size === 0) rooms.delete(room.code);
  }
  client.room = null;
}
function reject(ws, reason) { send(ws, { type: "error", reason }); }

const server = http.createServer((req, res) => {
  if (req.url === "/health") {
    res.writeHead(200, { "content-type": "application/json" });
    return res.end(JSON.stringify({ ok: true, service: "HAUNTED TAG", rooms: rooms.size, players: clients.size }));
  }
  res.writeHead(200, { "content-type": "text/plain" });
  res.end("HAUNTED TAG multiplayer service");
});
const wss = new WebSocket.Server({ server, maxPayload: MAX_MESSAGE_BYTES });

wss.on("connection", (ws) => {
  if (clients.size >= MAX_CLIENTS) { ws.close(1013, "Server full"); return; }
  const id = crypto.randomUUID();
  const client = { id, ws, name: "Player", room: null, lastMessageAt: Date.now(), messageCount: 0, lastPosition: null };
  clients.set(id, client);
  send(ws, { type: "welcome", id });

  ws.on("message", raw => {
    if (raw.length > MAX_MESSAGE_BYTES) { ws.close(1009, "Message too large"); return; }
    const now = Date.now();
    if (now - client.lastMessageAt >= 1000) { client.lastMessageAt = now; client.messageCount = 0; }
    if (++client.messageCount > MAX_MESSAGES_PER_SECOND) { reject(ws, "Rate limit exceeded"); return; }
    let msg;
    try { msg = JSON.parse(raw.toString()); } catch { reject(ws, "Invalid message"); return; }
    if (!msg || typeof msg.type !== "string") { reject(ws, "Invalid message type"); return; }

    if (msg.type === "list") {
      send(ws, { type: "room_list", rooms: publicRooms() });
      return;
    }
    if (msg.type === "create") {
      leaveRoom(client);
      const code = crypto.randomBytes(3).toString("hex").toUpperCase();
      const room = { code, private: true, players: new Map() };
      rooms.set(code, room);
      joinRoom(client, room, msg.name);
      return;
    }
    if (msg.type === "join") {
      const code = typeof msg.code === "string" ? msg.code.toUpperCase().replace(/[^A-Z0-9]/g, "").slice(0, 8) : "";
      const room = rooms.get(code);
      if (!room) { reject(ws, "Room not found"); return; }
      leaveRoom(client);
      joinRoom(client, room, msg.name);
      return;
    }
    if (msg.type === "join_public") {
      let room = [...rooms.values()].find(r => !r.private && r.players.size < MAX_ROOM_SIZE);
      if (!room) {
        const code = crypto.randomBytes(3).toString("hex").toUpperCase();
        room = { code, private: false, players: new Map() };
        rooms.set(code, room);
      }
      leaveRoom(client);
      joinRoom(client, room, msg.name);
      return;
    }
    if (msg.type === "pose") {
      if (!client.room) return;
      const p = msg.position;
      if (!p || ![p.x, p.y, p.z].every(Number.isFinite)) { reject(ws, "Invalid position"); return; }
      if (Math.abs(p.x) > MAX_COORDINATE || Math.abs(p.y) > MAX_COORDINATE || Math.abs(p.z) > MAX_COORDINATE) { reject(ws, "Position out of bounds"); return; }
      const next = { x: p.x, y: p.y, z: p.z };
      if (client.lastPosition) {
        const dx = next.x-client.lastPosition.x, dy = next.y-client.lastPosition.y, dz = next.z-client.lastPosition.z;
        if (Math.hypot(dx,dy,dz) > MAX_POSITION_STEP) { reject(ws, "Movement check failed"); return; }
      }
      client.lastPosition = next;
      const room = rooms.get(client.room);
      if (room) for (const peer of room.players.values()) if (peer.id !== client.id) send(peer.ws, { type: "pose", id: client.id, name: client.name, position: next });
      return;
    }
    reject(ws, "Unknown message");
  });

  ws.on("close", () => { leaveRoom(client); clients.delete(id); });
  ws.on("error", () => { leaveRoom(client); clients.delete(id); });
});

function joinRoom(client, room, requestedName) {
  if (room.players.size >= MAX_ROOM_SIZE) { reject(client.ws, "Room is full"); return; }
  const name = cleanName(requestedName) || "Player";
  const duplicate = [...room.players.values()].some(p => p.name.toLowerCase() === name.toLowerCase());
  client.name = duplicate ? name.slice(0, 12) + "_" + crypto.randomBytes(2).toString("hex") : name;
  client.room = room.code;
  room.players.set(client.id, client);
  send(client.ws, { type: "joined", id: client.id, name: client.name, room: roomSummary(room), players: [...room.players.values()].map(p => ({ id: p.id, name: p.name })) });
  for (const peer of room.players.values()) if (peer.id !== client.id) send(peer.ws, { type: "player_joined", id: client.id, name: client.name });
}
server.listen(PORT, "0.0.0.0", () => console.log("HAUNTED TAG server listening on " + PORT));
