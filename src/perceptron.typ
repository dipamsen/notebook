#import "../template.typ": blog-post, boxed, callout, canvas, custom-css, diagram, hscroll, theme
#import "@preview/cetz:0.4.0"
#import "@preview/fletcher:0.5.8" as fletcher: edge, node
#import "@preview/zebraw:0.6.1": zebraw

#show: blog-post.with(title: "The perceptron, and beyond", date: datetime(
  day: 10,
  month: 12,
  year: 2026
), description: "A story about the humble perceptron, and how it laid the foundations for modern deep learning.")

#let bu(x) = math.bold(math.upright(x))

#quote(
  [[The perceptron] is the embryo of a computer that will be able to walk, talk, see, write, reproduce itself and be conscious of its existence.],
  attribution: [Frank Rosenblatt, 1958 (as reported by the New York Times)],
  block: true
)

Modern LLMs can write code and solve _pretty complex_ math problems; yet deep down they're built out of billions of *multilayer perceptrons* -- a structure once dismissed by the pioneers of AI for being too simple to be useful, but now used in almost every AI system. Let's look at what this basic building block of modern AI actually is, and how it came to be.

In the early days of machine learning, researchers looked to the only example of general intelligence they had: *the human brain* -- a vast network of interconnected neurons, which work together and enable _intelligent_ behaviour.

// image of a neuron
#figure(image("media/neuron.png", width: 70%), caption: [A diagram of a biological neuron])


At any instant, a neuron has a threshold value; if the excitation of the neuron exceeds this threshold, the neuron fires an action potential (an impulse), which in turn excites or inhibits other neurons connected to it. More precisely, a neuron receives weighted electrochemical signals across its synapses, and if the sum of these inputs exceeds the threshold, it fires — propagating the signal down its axon to downstream neurons.

In 1943, Warren McCulloch and Walter Pitts proposed a mathematical model on how biological neurons fire, and showed that networks of such simplified neurons could compute any logical proposition, effectively demonstrating that neural networks were capable of universal logical computation.

A psychologist, Donald Hebb, proposed a rule for how biological learning happens (Hebbian learning), which is famously summarised as "neurons that fire together, wire together". He theorized that learning consists of the strengthening or weakening of synaptic connections between neurons based on experience. This approach to artificial intelligence, where intelligence is treated as an emergent behaviour of a large network of interconnected units, came to be known as *connectionism*.

Based upon the existing knowledge of the human nervous system, and previous work on connectionism, Frank Rosenblatt (1958) devised a machine called the *perceptron*, a computational model that mimicked the way biological neurons process information. 

= Rosenblatt's perceptron

The perceptron takes in a set of binary inputs, multiplies each by a corresponding numerical weight (representing synaptic strength), and sums the result. If the weighted sum exceeds a fixed threshold, the perceptron fires; outputting a 1, otherwise it outputs a 0.



#let color(body) = {
  set text(fill: orange)
  body
}

#figure(diagram({
  node((0, 0), $sum$, stroke: 1pt, shape: circle)

  node((-2, -2), $x_1$)
  node((-2, -1), $x_2$)
  node((-2, 0), $dots.v$, stroke: none)
  node((-2, 1), $x_n$)
  node((-2, 2), $1$)

  edge((-2, -2), (0, 0), color[$w_1$], "-|>", label-side: right, label-sep: 0mm)
  edge((-2, -1), (0, 0), color[$w_2$], "-|>", label-side: right, label-sep: 0mm)
  edge((-2, 1), (0, 0), color[$w_n$], "-|>", label-sep: 0mm)
  edge((-2, 2), (0, 0), color[$b$], "-|>", label-sep: 0mm)

  node((2, 0), {
    box(line(length: 3mm, stroke: theme.fg))
    box(line(length: 6mm, stroke: theme.fg, angle: 90deg))
    box(line(length: 3mm, stroke: theme.fg), baseline: -1.5em)
  }, stroke: 1pt, shape: circle)
  node((2, 0.5), $g(z)$)
  edge((0, 0), (2, 0), $z$, "-|>")

  edge((2, 0), (3, 0), "-|>")
  node((3, 0), $y$)
}), caption: [Mathematical description of the perceptron])


The perceptron can be understood as a binary classifier. It learns a function that maps its inputs $bu(x)$ to a single binary value $y in {0, 1}$.

$
  f(bu(x)) = g(z) = g(w_1 x_1 + w_2 x_2 + dots + w_n x_n + b)
$

where $g$ is called the *activation function*, which in this case is a threshold (step) function.

$
  g(z) = cases(1 quad &"if" z > 0, 0 quad &"otherwise")
$

Rosenblatt physically realised the perceptron as a machine, called the *Mark I Perceptron*, built at the Cornell Aeronautical Laboratory and funded by the US Navy. The machine was designed to perform image recognition. Its 'retina' consisted of a grid of 400 photocells, called sensory units. The outputs of these sensory units were connected randomly to a layer of 512 perceptrons, called association units. Finally, the outputs of the association layer were connected to the output layer of 8 perceptrons, called response units. The connections between the A-units and the R-units had adjustable weights, encoded using potentiometers. These weights were 'learned' by adjusting the potentiometers using electric motors during the learning process.

#figure(image("media/mark-1.png"), caption: [
  Rosenblatt and the Mark I Perceptron
])

= Learning

The perceptron was a simple yet powerful machine. It could learn to distinguish simple visual patterns, such as telling apart circles from squares, without being explicitly programmed any rules. Instead, it discovered its own rules by observing the patterns it was exposed to.

Rosenblatt introduced the *perceptron learning rule*, which is a simple iterative procedure that adjusts the weights of the perceptron so that it correctly classifies a set of labelled training examples. Initially, the perceptron is given a random set of weights.

For a given training example, the perceptron's output is compared to the desired output. There are three possible outcomes:
- *Correct*: the output matches the label. The weights remain unchanged.
- *False positive*: the perceptron outputs a 1, but the label is 0. The weights of all active inputs are decreased by some amount, making it less likely to fire on similar inputs.
- *False negative*: the perceptron outputs a 0, but the label is 1. The weights of all active inputs are increased by some amount, making it more likely to fire on similar inputs.

This process is repeated, cycling through the training examples, until the perceptron classifies all of them correctly.

Formally, the update rule is:
$
  w <- w + eta (y - hat(y)) bu(x)
$

where $y$ is the desired output, $hat(y)$ is the perceptron's output, and $eta$ is some constant value, called the *learning rate*. 

= Correctness and convergence

Not only is the learning rule simple and elegant, but it also has a convergence guarantee: If the perceptron is capable of learning the training examples and classifying them correctly, then the learning rule will converge to a set of weights that correctly classifies all of the training examples; in a finite number of iterations. (*Convergence Theorem*)

#callout[
*Convergence Theorem*: _Given a dataset $D$, such that $max ||x||_2 = beta$, and it is linearly separable by some unit vector $w^*$ by margin $gamma$:
$
gamma = min_(x) |w^* dot x|
$
then the perceptron learning algorithm converges after making at most $beta^2\/gamma^2$ misclassifications._

_Proof_: Suppose at some point, the perceptron misclassifies data point $(x^((i)), y^((i)))$. WLOG, assume $y^((i)) = 1$. Then the update rule is:
$
  w' = w + eta x^((i))
$
Then if we consider the inner product of $w'$ and $w^*$, we get:
$
  w^* dot w' = w^* dot w + eta x^((i)) dot w^*
$

But $x^((i)) dot w^* >= gamma$, thus $w^* dot w' >= w^* dot w + eta gamma$. This means, the update rule will increase the inner product of $w'$ and $w^*$ at each misclassification by at least $eta gamma$. So after $k$ misclassifications, the inner product of $w$ and $w^*$ will be at least $k eta gamma$. $(1)$
$
  w^* dot w_k >= k eta gamma
$

Now consider the norm of $w$:
$
  ||w'||_2^2 = ||w + eta x^((i))||_2^2 = ||w||^2 + eta^2 ||x^((i))||_2^2 + 2 eta x^((i)) dot w
$

Here, $||x^((i))||_2^2 <= beta^2$, and $2 eta x^((i)) dot w <= 0$ (since this example was misclassified). So:
$
  ||w'||_2^2 <= ||w||^2 + eta^2 beta^2
$
Thus, the squared norm of $w$ increases at each misclassification by at most $eta^2 beta^2$. This means, after $k$ misclassifications, the squared norm of $w$ will be at most $k eta^2 beta^2$. $(2)$
$
  ||w_k||_2^2 <= k eta^2 beta^2
$

Combining $(1)$ and $(2)$, and applying the Cauchy-Schwarz inequality, we get:
$
  &=> k eta gamma <= w_k dot w^* <= ||w_k||_2 <= sqrt(k) eta beta \
  &=> k eta gamma <= sqrt(k) eta beta\
  &=> #boxed[$ k <= beta^2 \/ gamma^2 $]
$

Thus, our learning algorithm must converge within $beta^2\/ gamma^2$ misclassifications.
]

While the perceptron algorithm is guaranteed to converge, there is a major catch hidden in the theorem's premise: the dataset has to be *linearly separable*.

= Limitations and Critique

Geometrically, the decision boundary for our classifier is $bu(w) dot bu(x) + b = 0$, which is a single hyperplane cutting the input space into two halves; a line in 2D, a plane in 3D, and so on. Everything on one side gets classified as $1$, and everything on the other as $0$. If there exists a hyperplane that cleanly separates the yes and no instances, the data is said to be *linearly separable*.

If there does not exist any such separating hyperplane, then actually, our perceptron learning algorithm will never converge, since it will never get to a state where it can classify every input instance in the dataset accurately, and it will keep iterating forever.

For simple functions like logical `AND` or `OR`, a single line is enough. But for something as elementary as `XOR`, where $(0, 0)$ and $(1, 1)$ output $0$ while $(0, 1)$ and $(1, 0)$ output $1$, no straight line can separate the two classes.

#let gate-plot(title, points, sep-line: false) = canvas(length: 1.5cm, {
  import cetz.draw: *
  let axis-col = theme.muted

  line((-0.25, 0), (1.45, 0), stroke: axis-col + 0.8pt, mark: (end: "stealth", fill: axis-col))
  line((0, -0.25), (0, 1.45), stroke: axis-col + 0.8pt, mark: (end: "stealth", fill: axis-col))
  content((1.6, 0), text(0.85em, axis-col)[$x_1$])
  content((0, 1.6), text(0.85em, axis-col)[$x_2$])

  if sep-line {
    line((0.35, 1.35), (1.35, 0.35), stroke: (paint: theme.accent, thickness: 1.1pt, dash: "dashed"))
  }

  for (pt, label) in points {
    if label == 1 {
      circle(pt, radius: 0.08, fill: theme.accent, stroke: theme.accent + 1pt)
    } else {
      circle(pt, radius: 0.08, fill: theme.bg, stroke: theme.fg + 1.2pt)
    }
  }

  content((0.6, -0.45), text(0.9em, weight: 600)[#title])
})

#figure(
  table(
    stroke: none,
    inset: 0pt,
    columns: 2,
    column-gutter: 3em,
    align: center,
    gate-plot("AND", (((0, 0), 0), ((1, 0), 0), ((0, 1), 0), ((1, 1), 1)), sep-line: true),
    gate-plot("XOR", (((0, 0), 0), ((1, 0), 1), ((0, 1), 1), ((1, 1), 0))),
  ),
  caption: [Filled dots denote output $1$ and hollow dots denote output $0$. A single line separates `AND`, but no straight line can separate `XOR`.],
  kind: image
)


In 1969, Marvin Minsky and Seymour Papert published _Perceptrons_, a rigorous mathematical analysis of what single-layer perceptrons could and could not compute. Despite its name, the book takes a critical view on Rosenblatt's idea. Beyond `XOR`, it showed that simple global properties like parity or geometric connectedness were fundamentally out of reach for a single linear threshold unit.

#figure(image("media/minsky-papert.png"), caption: [
  _Perceptrons_ by Minsky and Papert. The cover page of the book shows two similar-looking patterns with different connectivities -- the perceptron cannot learn to distinguish between them.
])

It turns out that many of these issues are solved by having multiple layers of perceptrons together; such models are capable of learning many otherwise linearly inseparable patterns, for instance `XOR` can be classified by a two-layer perceptron network. This was known to Rosenblatt, as well as Minsky and Papert. However, the problem was, the simple perceptron learning rule could not be generalised to learn the weights in a multilayer perceptron network.

A decade earlier, the _New York Times_ had reported Rosenblatt's claims that future perceptrons would walk, talk, see, and even achieve consciousness. Now, formal proofs had shown that a single perceptron couldn't even learn `XOR`. Furthermore, Minsky and Papert's book was widely miscited as claiming multilayer perceptrons couldn't solve this either. Enthusiasm and funding for connectionist research sharply declined, helping usher in the first "AI winter." It wouldn't be until a decade later that this winter came to an end.

= Beyond the perceptron

The core difficulty with training multilayer networks was figuring out how to update weights in the hidden layers. For a single perceptron, adjusting weights is straightforward because we can directly compare its output against the true label. In a multilayer network, however, we only know what the final output is supposed to be -- there is no obvious way to create rules to update our hidden layer weights.

The breakthrough came with *backpropagation*, popularized by Rumelhart, Hinton, and Williams in 1986. Backpropagation uses the chain rule of calculus to compute how much each weight across the entire network contributed to the final error, propagating gradients backward one layer at a time so every hidden weight can be updated via gradient descent. Along with differentiable activation functions, this made training *multilayer perceptrons* (MLPs) systematic. It was also shown that an MLP with even a single hidden layer can approximate virtually any continuous function, given enough neurons.

Take that same basic structure -- weighted sums passed through nonlinear activations, trained with backpropagation -- along with modern GPUs, massive datasets, and newer architectures like convolutional networks and transformers, and you arrive at today's deep learning systems. Rosenblatt's 1958 predictions might have been wildly premature, yet strangely today we have the very descendants of his simple classifier solving the #link("https://en.wikipedia.org/wiki/Riemann_hypothesis")[Riemann Hypothesis].

= References

1. W. McCulloch, J. Pitts. A logical calculus of the ideas immanent in nervous activity.

2. F. Rosenblatt. The Perceptron: A Probabilistic Model for Information Storage and Organization in the Brain.

3. M. Minsky, S. Papert. _Perceptrons: An Introduction to Computational Geometry_ (1969).

4. #link("https://en.wikipedia.org/wiki/Perceptron")[Perceptron] on Wikipedia

5. #link("https://www.youtube.com/watch?v=l-9ALe3U-Fg")[ChatGPT is made from 100 million of these [The Perceptron]], Welch Labs (YouTube)