<p align="center">
  <img src="docs/images/hero.png" alt="Astro. Talk to your Mac. It does the work, with the AI you choose." width="100%">
</p>

<p align="center">
  <b>Astro is a free, open source voice agent for the Mac.</b><br>
  Say what you want. Astro looks at the app in front, then clicks, types and scrolls for you.<br>
  It works with ChatGPT, Claude, Gemini, a model on your own Mac, or almost any other AI.
</p>

<p align="center">
  <a href="../../releases/latest"><img src="docs/images/download.png" alt="Download for Mac" width="220"></a>
</p>

<p align="center">
  <sub>macOS 14 or later · Apple and Intel · MIT license</sub>
</p>

<p align="center">
  <a href="#say-it">Say it</a> ·
  <a href="#what-it-does">What it does</a> ·
  <a href="#connect-any-ai">Connect any AI</a> ·
  <a href="#install">Install</a> ·
  <a href="#you-stay-in-charge">You stay in charge</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="#how-often-it-gets-it-right">Compared with others</a> ·
  <a href="#build-it-yourself">Build it yourself</a>
</p>

<p align="center">
  <a href="docs/videos/astro-demo.mp4"><img src="docs/images/demo.gif" alt="Animation: while someone says “Open Notes and write a shopping list with milk, eggs and coffee”, Notes is already opening. Astro’s violet pointer then writes the list." width="100%"></a><br>
  <a href="docs/videos/astro-demo.mp4"><b>Get the full demo video</b></a> <sub>(44 seconds, no sound)</sub>
</p>

> [!IMPORTANT]
> Astro is an early version and has not been tested widely. Watch it work, and start with small things.

## Say it

Hold <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>Space</kbd> and talk, or click the microphone in the bar to keep it listening. You can also type.

| You say | Astro |
|:--|:--|
| “Open Notes and write a shopping list” | opens Notes while you are still talking, then writes the list |
| “Where do I change the text size?” | draws a red ring around the button and tells you what to do |
| “Tell Sam and Mia I’m running late” | writes to each of them, and asks you before each message goes out |
| “Now make it bold” | knows what you mean, because it remembers your last request for five minutes |
| “No, wait” | drops what it was about to do and listens |
| “Stop” | stops at once |

## What it does

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/images/where.gif" alt="Demo: someone asks where to change the text size. Astro draws a red ring around the Aa button, and a bubble says: Click Aa, then pick a size.">
      <h3>Shows you where</h3>
      Ask where something is, and Astro circles it. Bubbles sit next to the thing they are about, with an arrow to it.
    </td>
    <td width="50%" valign="top">
      <img src="docs/images/ask.gif" alt="Demo: Astro writes an email to Sam, then asks next to the Send button: Shall I do this? The email is sent only after a click on Go ahead.">
      <h3>Asks before it matters</h3>
      Before it sends, buys, deletes or shares, Astro asks. The question appears next to the button, and only your click on <b>Go ahead</b> is a yes.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/images/cards.gif" alt="Demo: someone asks for the best way to the station. Three cards appear beside the map: Tram 4, Bus 12 and Bike.">
      <h3>Answers on the screen</h3>
      Answers appear as cards beside your window. Hold the mouse over one to copy, pin or close it. Pick the size and color you like.
    </td>
    <td width="50%" valign="top">
      <img src="docs/images/ai.png" alt="Astro’s Connection page with a menu of AIs: ChatGPT plan, OpenAI, Claude, Gemini, OpenRouter, Ollama on this Mac and another service.">
      <h3>Uses the AI you pick</h3>
      Bring a plan, a key or a model on your own Mac. You can switch at any time.
    </td>
  </tr>
</table>

**And there is more to it:**

- **It has its own pointer.** You can see where Astro works, and your own pointer stays where you left it.
- **It looks before it acts.** Before each round of steps, Astro reads the app in front and looks at a picture of it.
- **It checks its work.** Astro compares what you asked for with what it did. If something is clearly missing, it finishes the job or tells you what is left.
- **It keeps going.** There is no limit on the number of steps. Astro stops when the work is done, when it goes in circles, or when you say so.
- **It gets out of your way.** When you use the mouse or keyboard, Astro waits.
- **It keeps a log.** Every request and step is listed on the **Activity** page, on your Mac only, for 14 days.

<sub>The demos and pictures on this page are simulated, with made-up content. They are not recordings of the app. How fast Astro works depends on the AI you connect.</sub>

## How often it gets it right

| App | Right | Wrong | Tries |
|:--|--:|--:|--:|
| **Astro 0.9.0** with `gpt-6-luna` | 93% | 7% | 28 |
| Freefall with `gpt-6-luna` | 87% | 13% | 30 |
| Freefall with `claude-haiku-5.5` | 87% | 13% | 30 |
| Freefall with `gemini-3.1-flash-lite` | 67% | 33% | 30 |
| NanoSkydive with a local model | 83% | 17% | 24 |
| FlashCUA | 74% | 26% | 50 |

<sub>Each app was tested on different tasks, and some were harder than others, so this is not a ranking. Astro's 28 spoken requests ran on a simulated Mac with a real AI. <a href="docs/BENCHMARKS.md">All tests and sources</a></sub>

## Connect any AI

Open the **Connection** page, pick an AI, paste a key or an address, pick a model and press **Test**. The test uses a made-up screen, never yours. It tells you if the AI works, if it can see pictures, and how fast its first step comes.

| AI | What you need | Tried with a real account or key |
|:--|:--|:--|
| **ChatGPT plan** | OpenAI’s Codex tool and a sign-in | Yes |
| **OpenAI, Claude, Gemini, OpenRouter** | A key | Not yet |
| **Ollama, on your own Mac** | Ollama and a model | Not yet |
| **Another service or app**, such as LM Studio at `http://localhost:1234/v1` | Its address, and a key if it asks for one | Not yet |

<details>
<summary><b>How this works with so many AIs</b></summary>
<br>

- The AI does not need computer use of its own. Any AI that can follow Astro’s way of writing steps can control the Mac, and the test tells you if yours can.
- Some OpenAI, Claude and Gemini models have computer use built in. For the ones Astro knows, the test tries both ways and takes the quicker one. You can also choose yourself.
- An AI that can’t see pictures works from the names of controls and the text on the screen.
- “Another service” takes addresses in the style of OpenAI or Claude, and Astro finds out which one it is. An address outside your Mac has to start with `https`.
- The safety questions are the same for every AI.

</details>

## Install

1. **Download** `Astro.zip` from the [newest release](../../releases/latest), open it, and move Astro to Applications.
2. **Open it.** Astro is not registered with Apple, so macOS stops it the first time. Go to **System Settings › Privacy & Security** and choose **Open Anyway**.
3. **Allow three things** on Astro’s **Permissions** page:

   | Permission | Why Astro needs it |
   |:--|:--|
   | Accessibility | to read buttons, press them and type |
   | Screen Recording | to see the app in front |
   | Microphone and Speech | to hear you |

4. **Connect an AI** on the **Connection** page. Then hold <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>Space</kbd> and talk.

Every download starts blank, with no account, key or personal setting in it.

<details>
<summary><b>Updating from an older version</b></summary>
<br>

Open the new Astro. It looks for older copies in Applications and Downloads, quits them, takes their place and moves them to the Trash. It never touches a newer copy or another app. If macOS does not allow it, Astro tells you which copy to remove yourself.

Coming from 0.4.0, 0.5.0 or 0.6.0, macOS asks for the permissions once more, because 0.9.0 is signed with another certificate. In **System Settings › Privacy & Security**, open Accessibility, Screen Recording, Microphone and Speech Recognition, remove the old Astro from each list where it stands, and allow the new one.

</details>

## You stay in charge

You decide how much Astro asks, on the **Permissions** page:

| Mode | What Astro asks about |
|:--|:--|
| **Before risky steps**, the normal setting | Anything that sends, buys, deletes, shares or runs in a terminal. Also buttons without a name, and addresses you did not mention. |
| **Less often**, called auto mode | Still everything that sends, buys, deletes or shares, and Return in a terminal. The smaller questions are left out. |

> [!NOTE]
> Auto mode is off until you turn it on. A web page or a misheard word can mislead the AI, so read each question before you click **Go ahead**.

This is true in both modes:

- Press <kbd>Esc</kbd> twice or say “stop”, and Astro stops. **Pause** in the bar keeps it from listening and acting.
- Astro never types into password fields, and covers them in pictures.
- It does not look at password managers, many well-known banks, or anything you add under **Never look at**.

Rules in the code decide when Astro asks, and the AI can only add caution. The rules go by the names of buttons and apps, in 33 languages, so they can miss one.

## Privacy

| What | Where it goes |
|:--|:--|
| **Your voice** | is turned into text on your Mac. |
| **Your words and the app in front** | go to the AI you connected, and nowhere else. That includes unfinished sentences, and the text and a picture of the app. |
| **Your keys** | are kept in the Mac’s Keychain. |
| **Astro’s answers** | are never saved. |
| **The log** | stays on your Mac for 14 days. It holds what you said, but no pictures and not what Astro typed. |

You can turn pictures off on the **Connection** page.

## Build it yourself

You need macOS 14 or later and Xcode’s command line tools. Astro uses no third-party packages.

```sh
./scripts/build-app.sh
open build/Astro.app
```

| Folder | What is in it |
|:--|:--|
| `Sources/AstroCore` | The logic: AI connections, the task loop and the safety rules |
| `Sources/Astro` | The Mac app: bar, bubbles, voice, eyes and hands |

After a new build with the default signing, macOS may ask for the permissions again.

See [Astro and the alternatives](docs/BENCHMARKS.md) for how often each gets it right, and where the numbers come from.

See [The math in Astro](docs/MATH.md) for the formulas behind the pointer, the bubbles and the clicks, and the basics of how an AI model calculates.

See the [changelog](CHANGELOG.md) for what is new, and what has not been tested yet.

## License

[MIT](LICENSE). Free to use, change and share.

<sub>Astro is an independent project. It is not made or endorsed by OpenAI, Anthropic, Google or Apple.</sub>
