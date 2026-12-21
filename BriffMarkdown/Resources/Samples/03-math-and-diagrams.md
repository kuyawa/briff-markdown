# Math & diagrams

Equations and diagrams should feel like part of the page, not attachments. Both are rendered locally and follow the current appearance.

## Inline mathematics

Euler’s identity, $e^{i\pi}+1=0$, is often called the most beautiful equation in mathematics. A quadratic formula can sit in a sentence too: $x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}$.

## Display mathematics

The Gaussian integral is a classic:

$$
\int_{-\infty}^{\infty} e^{-x^2}\,dx = \sqrt{\pi}
$$

And a small matrix:

$$
A = \begin{pmatrix} a & b \\ c & d \end{pmatrix}, \qquad \det(A) = ad - bc
$$

## A diagram for an idea

```mermaid
flowchart LR
    A["Draft an idea"] --> B{"Does it read clearly?"}
    B -->|"Yes"| C["Show the preview"]
    B -->|"Not yet"| D["Edit the source"]
    D --> B
```

## A sequence of steps

```mermaid
sequenceDiagram
    participant Writer
    participant Preview
    participant Disk
    Writer->>Preview: Change a sentence
    Preview-->>Writer: Render the result
    Writer->>Disk: Save automatically
    Disk-->>Writer: Keep the note safe
```

> [!TIP]
> If a diagram has a syntax error, the block falls back to its source so you can see exactly what to fix.
