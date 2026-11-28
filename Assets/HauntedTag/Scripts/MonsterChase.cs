using UnityEngine;
using UnityEngine.AI;

/// <summary>
/// Simple, non-graphic single-monster chase behaviour.
/// Requires a NavMeshAgent and a baked NavMesh in the level.
/// </summary>
[RequireComponent(typeof(NavMeshAgent))]
public class MonsterChase : MonoBehaviour
{
    [SerializeField] private Transform playerTarget;
    [SerializeField] private float updateInterval = 0.2f;
    [SerializeField] private float stopDistance = 1.6f;

    private NavMeshAgent agent;
    private float nextUpdateTime;

    private void Awake()
    {
        agent = GetComponent<NavMeshAgent>();
    }

    private void Update()
    {
        if (playerTarget == null || agent == null || !agent.isOnNavMesh)
            return;

        if (Time.time >= nextUpdateTime)
        {
            nextUpdateTime = Time.time + Mathf.Max(0.05f, updateInterval);
            agent.stoppingDistance = stopDistance;
            agent.SetDestination(playerTarget.position);
        }
    }

    public void SetPlayerTarget(Transform target)
    {
        playerTarget = target;
    }
}
