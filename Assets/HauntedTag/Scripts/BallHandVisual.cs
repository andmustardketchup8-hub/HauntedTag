using UnityEngine;
using GorillaLocomotion;

/// <summary>
/// Creates two simple sphere visuals and keeps them at the GorillaLocomotion hand followers.
/// Add this component to one active scene object after the GorillaLocomotion Player is initialized.
/// </summary>
public class BallHandVisual : MonoBehaviour
{
    [Header("Appearance")]
    [SerializeField] private float sphereRadius = 0.085f;
    [SerializeField] private Color leftColor = new Color(0.25f, 0.75f, 1f);
    [SerializeField] private Color rightColor = new Color(1f, 0.55f, 0.2f);

    private Transform leftFollower;
    private Transform rightFollower;
    private Transform leftBall;
    private Transform rightBall;

    private void Start()
    {
        if (Player.Instance == null)
        {
            Debug.LogError("BallHandVisual: GorillaLocomotion.Player.Instance was not found. Add and initialize the GorillaLocomotion Player first.");
            enabled = false;
            return;
        }

        leftFollower = Player.Instance.leftHandFollower;
        rightFollower = Player.Instance.rightHandFollower;

        if (leftFollower == null || rightFollower == null)
        {
            Debug.LogError("BallHandVisual: Assign both hand follower transforms on the GorillaLocomotion Player.");
            enabled = false;
            return;
        }

        leftBall = CreateBall("Left Ball Hand", leftColor);
        rightBall = CreateBall("Right Ball Hand", rightColor);
    }

    private Transform CreateBall(string objectName, Color color)
    {
        GameObject ball = GameObject.CreatePrimitive(PrimitiveType.Sphere);
        ball.name = objectName;
        ball.transform.localScale = Vector3.one * sphereRadius * 2f;

        Collider ballCollider = ball.GetComponent<Collider>();
        if (ballCollider != null)
            Destroy(ballCollider);

        Renderer renderer = ball.GetComponent<Renderer>();
        renderer.material = new Material(Shader.Find("Universal Render Pipeline/Lit") ?? Shader.Find("Standard"));
        renderer.material.color = color;

        return ball.transform;
    }

    private void LateUpdate()
    {
        if (leftBall != null && leftFollower != null)
            leftBall.SetPositionAndRotation(leftFollower.position, leftFollower.rotation);

        if (rightBall != null && rightFollower != null)
            rightBall.SetPositionAndRotation(rightFollower.position, rightFollower.rotation);
    }

    private void OnDestroy()
    {
        if (leftBall != null) Destroy(leftBall.gameObject);
        if (rightBall != null) Destroy(rightBall.gameObject);
    }
}
