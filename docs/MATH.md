# The math in Astro

The formulas Astro 0.9.0 calculates with, and where each one is in the code.

There are two kinds of math when you use Astro:

- **Astro's own math** runs on your Mac. It turns the AI's answer into a place on your screen, moves the pointer, draws the bubbles and notices when work goes in circles. That is parts 1 to 6, and all of it is in this repository.
- **The AI's math** runs inside the AI you connect. Astro sends it words and a picture and gets words back. [Part 7](#7-inside-the-ai-model) has the standard formulas behind such models. They are general knowledge, not Astro's code.

Lengths are in points, times in seconds and angles in radians, unless it says otherwise. Two short forms are used throughout:

```math
\mathrm{clamp}(x, a, b) = \min(\max(x, a), b) \qquad\qquad \mathrm{mix}(a, b, x) = a + (b - a)\,x
```

## Contents

1. [From the AI's answer to a place on the screen](#1-from-the-ais-answer-to-a-place-on-the-screen)
2. [The pointer](#2-the-pointer)
3. [The bubbles](#3-the-bubbles)
4. [Rings and arrows](#4-rings-and-arrows)
5. [Is the work getting on?](#5-is-the-work-getting-on)
6. [Voice and waiting](#6-voice-and-waiting)
7. [Inside the AI model](#7-inside-the-ai-model)

## 1. From the AI's answer to a place on the screen

### Size of the screenshot

[`Eyes.swift`](../Sources/Astro/Eyes.swift). The part of the screen with the app is $`w \times h`$ points. The picture gets this many pixels per point:

```math
k = \min\left(2,\; \frac{1400}{\max(w, h)}\right)
```

So the longer side has at most 1,400 pixels, and a small window is never blown up more than twice.

### Picture to screen, and back

[`Scene.swift`](../Sources/AstroCore/Scene.swift). The AI names a pixel $`(x, y)`$ in a picture of $`W \times H`$ pixels. The picture shows the area that begins at $`(X_0, Y_0)`$ and is $`S_w \times S_h`$ points big.

```math
X = X_0 + \frac{x}{W}\,S_w \qquad\qquad Y = Y_0 + \frac{y}{H}\,S_h
```

```math
x = \left\lfloor \frac{X - X_0}{S_w}\,W \right\rfloor \qquad\qquad y = \left\lfloor \frac{Y - Y_0}{S_h}\,H \right\rfloor
```

A pixel outside the picture is refused.

### Each AI counts differently

Gemini gives positions from 0 to 999, whatever the size of the picture ([`GeminiFormat.swift`](../Sources/AstroCore/GeminiFormat.swift)):

```math
x = \left\lfloor \frac{g_x\,W}{1000} \right\rfloor \qquad\qquad y = \left\lfloor \frac{g_y\,H}{1000} \right\rfloor
```

Scrolling is turned into pages:

| AI | Pages |
|:--|:--|
| Gemini | $`\text{distance} / 1000`$ |
| OpenAI | $`\lvert \text{scroll} \rvert / H`$, with the height $`H`$ of the picture |
| Claude | $`\text{amount} / 10`$ |

### Scrolling

[`MacBody.swift`](../Sources/Astro/MacBody.swift). For $`p`$ pages in a window that is $`L`$ long in that direction, Astro sends 8 small steps, 16 ms apart:

```math
\text{step} = \pm\,\mathrm{clamp}\left(\frac{0.8\,L\,p}{8},\; -20000,\; 20000\right)
```

With one page, the 0.8 leaves a fifth of the old one in view.

### Did the screen change?

[`Eyes.swift`](../Sources/Astro/Eyes.swift). Two small gray pictures $`A`$ and $`B`$, 480 pixels on the longer side, with gray values from 0 to 255. The screen changed when more than 14 pixels differ by more than 14:

```math
\sum_i \left[\, \lvert A_i - B_i \rvert \gt 14 \,\right] \gt 14
```

The square brackets are 1 when the statement in them is true, and 0 when it is not.

## 2. The pointer

### Time for a move

[`Glide.swift`](../Sources/AstroCore/Glide.swift), with the values from [`Look.swift`](../Sources/Astro/Look.swift). For a distance $`d`$:

```math
T = 0.08 + (0.18 - 0.08)\,\sqrt{\min\left(1,\; \frac{d}{1600}\right)}
```

A move of 400 points takes 0.13 seconds. No move takes longer than 0.18.

### Speeding up and settling

With $`u = \mathrm{clamp}(t / T,\, 0,\, 1)`$:

```math
s(u) = 1 - \left(1 - u^{\,p}\right)^3 \qquad p = \begin{cases} 1.5 & \text{from rest} \\ 2 & \text{in the middle of another move} \end{cases}
```

### The curve

A move is not a straight line. It bows to the side by up to $`h`$, square to the line from $`P_0`$ to $`P_1`$:

```math
h = \min(0.07\,d,\; 54) \qquad\qquad \vec{b} = \pm\,\frac{h}{d}\begin{pmatrix} d_y \\ -d_x \end{pmatrix}
```

The sign is plus for moves to the right and minus for moves to the left. If the pointer was already moving with speed $`\vec{v}_0`$, that speed fades out on the way:

```math
\vec{P}(t) = \vec{P}_0 + (\vec{P}_1 - \vec{P}_0)\,s + \vec{b}\cdot 4s(1 - s) + \vec{v}_0\,T\,u\,(1 - u)^3
```

$`4s(1-s)`$ is 0 at both ends and 1 in the middle, so the move begins and ends in exactly the right place. The last term has the slope $`\vec{v}_0`$ at the start and the other terms have none, so nothing jolts.

The speed at any moment is measured from the curve itself, with $`\varepsilon = 0.0005`$:

```math
\vec{v}(t) \approx \frac{\vec{P}(t + \varepsilon) - \vec{P}(t - \varepsilon)}{2\,\varepsilon}
```

### Leaning into a move

[`Pointer.swift`](../Sources/Astro/Pointer.swift). The arrow turns with its sideways speed $`v_x`$, by 0.38 radians (about 22°) at most:

```math
\alpha = -0.38 \cdot \mathrm{clamp}\left(\frac{v_x}{9000},\, -1,\, 1\right)
```

### The trail

[`Pointer.swift`](../Sources/Astro/Pointer.swift). The trail shows where the arrow was in the last 0.11 seconds, with 12 points for each new frame. A point of the age $`a`$, at the distance $`r`$ from the head, gets this half width in a layer that is $`w`$ wide:

```math
y = \max\left(1 - \frac{a}{0.11},\, 0\right) \qquad c = \min\left(1,\, \frac{r}{w/2 + 1}\right)
```

```math
\text{half width} = \frac{w}{2}\; y^{1.4}\,\sqrt{1 - (1 - c)^2}
```

$`y^{1.4}`$ makes the tail thin, and the root makes the head round like a circle. Three layers lie on top of each other, $`8 \cdot 1.6`$, $`8 \cdot 1.25`$ and $`8 \cdot 0.9`$ points wide. The two edges are the path moved along its normal, which comes from the points before and after:

```math
\vec{n}_i = \frac{1}{\lVert P_{i+1} - P_{i-1} \rVert}\begin{pmatrix} -(P_{i+1} - P_{i-1})_y \\ (P_{i+1} - P_{i-1})_x \end{pmatrix}
```

### Following your pointer

[`Glide.swift`](../Sources/AstroCore/Glide.swift). While Astro rests, its small pointer follows yours like a critically damped spring: as quickly as possible without swinging back and forth. The equation, with $`x`$ as the way that is left and $`q = 17`$:

```math
\ddot{x} + 2q\,\dot{x} + q^2 x = 0
```

It has an exact solution, so the result does not depend on the frame rate:

```math
k = v_0 + q\,x_0 \qquad x(t) = (x_0 + k\,t)\,e^{-qt} \qquad v(t) = (v_0 - q\,k\,t)\,e^{-qt}
```

It stops when less than 0.1 points and 2 points per second are left.

## 3. The bubbles

### How fast words appear

[`BubbleMotion.swift`](../Sources/AstroCore/BubbleMotion.swift). $`n`$ letters are waiting. The speed Astro wants, in letters per second:

```math
v_w = \min\left(80,\; 38 + 0.15\,\max(0,\, n - 80)\right) \cdot \begin{cases} 1 & \text{the text is complete} \\ \mathrm{clamp}(n / 14,\; 0.25,\; 1) & \text{more is coming} \end{cases}
```

The real speed moves toward it, so it never jumps. For a frame of $`\Delta t`$ seconds:

```math
v \leftarrow v + (v_w - v)\,\min(1,\; 6\,\Delta t) \qquad\qquad m \leftarrow m + v\,\Delta t
```

$`m`$ is how many letters are out. The newest nine are still fading in, and letter $`i`$ has the strength

```math
\mathrm{clamp}\left(\frac{m - i}{9},\, 0,\, 1\right)
```

### A bubble divides like a cell

[`BubbleMotion.swift`](../Sources/AstroCore/BubbleMotion.swift). The time $`t`$ runs from 0 to 1. The neck breaks at $`t_b = 0.42`$. Before that a bud swells out, and after that it grows into the new card.

```math
\sigma(x) = x^2\,(3 - 2x) \quad \text{for } 0 \le x \le 1 \qquad\qquad o = \sigma\left(\frac{t}{t_b}\right) \qquad g = \frac{t - t_b}{1 - t_b}
```

**The bud.** Its full size $`B`$ and its size on the way:

```math
B = \min\left(48,\; h_{new},\; w_{new},\; \max(30,\, h_{old})\right) \qquad\qquad \text{size} = \mathrm{mix}(0.6\,B,\; B,\; o)
```

**Growing.** Size and place follow a damped spring $`f`$. A small extra term makes it end at exactly 1:

```math
f(x) = 1 - e^{-8x}\left(\cos 5x + \tfrac{8}{5} \sin 5x\right) \qquad\qquad e(g) = f(g) + \left(1 - f(1)\right) g^3
```

```math
w = \mathrm{mix}(B,\, w_{new},\, e) \qquad h = \mathrm{mix}(B,\, h_{new},\, e) \qquad \text{corner} = \min\left(\mathrm{mix}\left(\tfrac{B}{2},\, 18,\, \min(1, e)\right),\; \tfrac{w}{2},\; \tfrac{h}{2}\right)
```

The factor $`\tfrac{8}{5}`$ is the damping divided by the frequency. It makes the spring start with the speed 0.

**The neck.** It holds the round side of the bud at the angle $`\theta = 1.2`$. With $`r`$ as the radius there and $`D`$ as the distance from the old card's edge to the middle of that round side, its length and its half width in the middle are

```math
\text{gap} = \max(0,\; D - r\cos\theta) \qquad\qquad \text{half} = 0.85\,r\,(1 - o^3)
```

The half width is 0 at $`o = 1`$, and that is when it breaks. Its foot on the old card is $`r \cdot \mathrm{mix}(1.9,\, 1.35,\, o)`$ wide to each side. After the break both ends are pulled back by the factor $`1 - \sigma(g / 0.32)`$. The sides of the neck are cubic Bézier curves, see [part 4](#4-rings-and-arrows).

**More words on the way.** If the card gets a new size at the time $`t_1`$, the old way and the new one are blended, so nothing jumps:

```math
\text{shape}(t) = \mathrm{mix}\left(\text{old}(t),\; \text{new}(t),\; \sigma\left(\frac{t - t_1}{1 - t_1}\right)\right)
```

### Where a bubble goes

[`Bubbles.swift`](../Sources/AstroCore/Bubbles.swift). For a note about a control, Astro tries the four sides at the distances 62, 10 and 136.4 points. A spot $`R`$ is better the less it covers of the other controls $`C_j`$:

```math
\text{covered}(R) = \mathrm{round}\left(8 \cdot \frac{\sum_j \mathrm{area}(R \cap C_j)}{\mathrm{area}(R)}\right)
```

Spots with the lowest number are tried first. The first one that is free and has room for at least 60% of the text's height is taken.

If something has to be covered, the cheapest place is taken. Here a small button counts as much as a big field, and Astro's own things $`A_k`$ count ten times as much as the field in use and the control it is about to press, $`K_j`$:

```math
\text{cost} = \sum_j \frac{\mathrm{area}(R \cap K_j)}{\mathrm{area}(K_j)} + 10 \sum_k \frac{\mathrm{area}(R \cap A_k)}{\mathrm{area}(A_k)}
```

A usual spot is kept when its cost is at most 0.25 above the lowest one.

### How long a bubble stays

[`Bubbles.swift`](../Sources/AstroCore/Bubbles.swift). For a text of $`n`$ words:

```math
\text{seconds} = \max\left(6,\; 2 + \frac{n}{3}\right)
```

## 4. Rings and arrows

[`Drawing.swift`](../Sources/AstroCore/Drawing.swift). $`f`$ is the size of the note's text.

### The ring

The ring is a superellipse, a shape between an ellipse ($`n = 2`$) and a rectangle ($`n \to \infty`$):

```math
\left\lvert \frac{x}{a} \right\rvert^n + \left\lvert \frac{y}{b} \right\rvert^n = 1
```

$`a`$ and $`b`$ are half the width and height of the control's box with some room around it. Astro takes the smallest $`n`$ from 2.2 to 12, in steps of 0.2, with which the corners of the control stay inside. With $`x_c`$ and $`y_c`$ as the corner's place, as parts of $`a - \delta`$ and $`b - \delta`$:

```math
x_c^{\,n} + y_c^{\,n} \lt 0.97
```

It is drawn with 161 points, $`t`$ from 0 to 1, beginning on the left:

```math
\varphi = \pi + 2\pi t \qquad\qquad \delta = \min(0.2\,f,\; 0.1\,a,\; 0.1\,b)
```

```math
x = x_m + (a - \delta t^3)\,\mathrm{sgn}(\cos\varphi)\,\lvert\cos\varphi\rvert^{2/n} \qquad\qquad y = y_m + (b - \delta t^3)\,\mathrm{sgn}(\sin\varphi)\,\lvert\sin\varphi\rvert^{2/n}
```

$`\delta t^3`$ pulls the end inward a little, because a hand does not end exactly where it began. The line gets thinner like one from a pen. For point number $`i`$:

```math
\text{width} = \left(0.08 + 0.11\,e^{-5t}\right) f \cdot \min\left(0.3 + \tfrac{i}{4},\; 1\right)
```

### The arrow

The arrow from a note to a control is a cubic Bézier curve with 25 points:

```math
P(t) = (1 - t)^3 P_0 + 3(1 - t)^2 t\,P_1 + 3(1 - t)\,t^2 P_2 + t^3 P_3
```

$`P_0`$ is at the note and $`P_3`$ at the control. For an arrow to the side, $`P_1 = P_0 + \vec{m}`$ and $`P_2 = P_3 - \vec{m}`$ with $`\vec{m} = (0.45\,\Delta x,\; 0)`$, so it leaves and arrives level. For an arrow up or down it is $`(0,\; 0.45\,\Delta y)`$. If it is too steep for that, $`\vec{m}`$ is a third of the whole way, and the curve becomes a straight line.

The two arms of the head are $`0.8\,f`$ long and stand 0.47 radians (about 27°) to each side:

```math
\beta = \mathrm{atan2}(-m_y,\, -m_x) \qquad\qquad \text{arm}_{\pm} = P_3 + 0.8\,f\begin{pmatrix} \cos(\beta \pm 0.47) \\ \sin(\beta \pm 0.47) \end{pmatrix}
```

## 5. Is the work getting on?

[`Memory.swift`](../Sources/AstroCore/Memory.swift). Astro has no limit for the number of steps, so it has to notice when nothing new comes.

**Same picture.** Both screens are shrunk to 24 × 24 gray spots. They are the same when fewer than 6 of the 576 spots differ by more than 24:

```math
\sum_{i=1}^{576} \left[\, \lvert A_i - B_i \rvert \gt 24 \,\right] \lt 6
```

**News.** $`L`$ is the set of lines on the screen, $`S`$ the same lines with every number replaced by `#`, and $`K`$ is all that was seen before. A look brings news when

```math
\lvert S \setminus K \rvert \ge \max\left(1,\, \left\lfloor \tfrac{\lvert S \rvert}{10} \right\rfloor\right) \quad \text{or} \quad \lvert L \setminus K \rvert \ge \max\left(3,\, \left\lfloor \tfrac{3 \lvert L \rvert}{10} \right\rfloor\right)
```

A counter that ticks is no news, but a new page of numbers is.

**Quiet looks.** Each look without news adds to $`q`$, and news sets it back to 0:

| What the look was like, the first that fits | Added to $`q`$ |
|:--|--:|
| An answer without any step, and no waiting | 3 |
| Only lines changed that had just changed before, 30% of the page at most | 0.1 |
| The screen is a new one, or a step changed something | 0.25 |
| Astro waited | 0.5 |
| Anything else | 1 |

At $`q \ge 20`$ the AI is told. At $`q \ge 40`$ Astro stops.

**The very same steps.** After 120 equal rounds in a row the AI is told. After 240 Astro stops, or after 600 when you asked for many things.

**Going in circles.** Every time a step is repeated on the same screen it adds 1, or 0.25 if macOS saw a change. At 2 the AI is told.

## 6. Voice and waiting

### How loud you are

[`Ear.swift`](../Sources/Astro/Ear.swift). For $`N`$ samples $`x_i`$ from the microphone:

```math
\mathrm{RMS} = \sqrt{\frac{1}{N}\sum_{i=1}^{N} x_i^2} \qquad\qquad \mathrm{dB} = 20\,\log_{10}\left(\max(\mathrm{RMS},\, 10^{-5})\right)
```

```math
\text{level} = \mathrm{clamp}\left(\frac{\mathrm{dB} + 50}{40},\, 0,\, 1\right)
```

So −50 dB is silence and −10 dB is full.

### Old words or new ones

[`Speech.swift`](../Sources/AstroCore/Speech.swift). Speech recognition sends its text again and again. The new text $`b`$ continues the old one $`a`$ when it is at least as long and 70% of the old words are at the same place:

```math
\lvert b \rvert \ge \lvert a \rvert \quad \text{and} \quad \sum_{i=1}^{\lvert a \rvert} [\, a_i = b_i \,] \ge 0.7\,\lvert a \rvert
```

It is a new beginning when the old one has 4 words or more, the new one is at most half as long, and the first word is another one.

### How long to wait for the AI

[`Codex.swift`](../Sources/AstroCore/Codex.swift). With a ChatGPT plan, Astro asks a second time when the first words take unusually long. $`\tilde{t}`$ is the middle value (median) of the last 9 waiting times:

```math
\text{wait} = \mathrm{clamp}\left(2.2\,\tilde{t},\; 3.5,\; t_{max}\right)
```

| Thinking | $`t_{max}`$ | With fewer than 3 times to go by |
|:--|--:|--:|
| Fast | 10 s | 5 s |
| Balanced | 20 s | 12 s |
| Smart | 40 s | 25 s |

## 7. Inside the AI model

**None of this is Astro's code.** It is the textbook math of the transformer, the design most language models are built on ([Vaswani et al., 2017](https://arxiv.org/abs/1706.03762)). Companies don't publish every detail of their models, so a certain model may do parts of it differently.

**1. Words become numbers.** The text is cut into tokens, which are words or pieces of words. Each token gets a vector from a learned table $`E`$. Pictures are cut into patches that get vectors, too.

```math
x_i = E_{\text{token}_i} \in \mathbb{R}^d
```

**2. Every token looks at the others.** This is attention. Three learned matrices turn the vectors $`X`$ into questions, keys and values:

```math
Q = X W_Q \qquad K = X W_K \qquad V = X W_V
```

```math
\mathrm{Attention}(Q, K, V) = \mathrm{softmax}\left(\frac{Q K^{\top}}{\sqrt{d_k}} + M\right) V
```

$`Q K^{\top}`$ measures how well each question fits each key. $`\sqrt{d_k}`$ keeps the numbers from getting too big. The mask $`M`$ is $`-\infty`$ for tokens that come later, so the model can't look ahead. Softmax turns any numbers into shares that add up to 1:

```math
\mathrm{softmax}(z)_i = \frac{e^{z_i}}{\sum_j e^{z_j}}
```

Many of these run side by side and are put together:

```math
\mathrm{MultiHead}(X) = \left[\, \text{head}_1;\; \dots;\; \text{head}_h \,\right] W_O
```

**3. Each token is worked on by itself.** A small network with a bend $`\phi`$ in the middle, such as ReLU, $`\phi(x) = \max(0, x)`$:

```math
\mathrm{FFN}(x) = W_2\,\phi(W_1 x + b_1) + b_2
```

**4. One layer.** Steps 2 and 3 are added to what was there, after a normalization. A common form is

```math
X' = X + \mathrm{MultiHead}(\mathrm{Norm}(X)) \qquad\qquad X'' = X' + \mathrm{FFN}(\mathrm{Norm}(X'))
```

```math
\mathrm{Norm}(x) = \gamma \odot \frac{x - \mu}{\sqrt{\sigma^2 + \epsilon}} + \beta
```

Here $`\mu`$ and $`\sigma^2`$ are the mean and variance of the numbers in $`x`$, and $`\gamma`$ and $`\beta`$ are learned. Such layers are stacked, often dozens of them.

**5. The next token.** The last vector becomes one number $`z_i`$ for each token the model knows, and those become probabilities. The temperature $`\tau`$ decides how daring the choice is:

```math
P(\text{next} = i) = \frac{e^{z_i / \tau}}{\sum_j e^{z_j / \tau}}
```

A small $`\tau`$ nearly always takes the likeliest token. One is picked, added to the text, and it starts again. That is why answers arrive piece by piece, and why the [words in a bubble](#how-fast-words-appear) need a calm speed of their own.

**6. How it learned.** In training the model guesses the next token of many texts. The loss is high when it gave the right one a low probability:

```math
\mathcal{L} = -\frac{1}{N} \sum_{i=1}^{N} \log P(\text{token}_i \mid \text{token}_1, \dots, \text{token}_{i-1})
```

All learned numbers $`\theta`$ are then moved a little in the direction that lowers it, with the step size $`\eta`$, over and over:

```math
\theta \leftarrow \theta - \eta\,\nabla_{\theta} \mathcal{L}
```

Astro doesn't train any AI. It only asks the one you connected.
