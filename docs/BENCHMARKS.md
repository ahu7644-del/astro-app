# Astro and the alternatives

How often each one gets a request right, and how often wrong. As of December 23, 2026.

> [!IMPORTANT]
> **These apps have not been run on the same tasks yet.** Each row below is a different test, and some tests are much harder than others. A higher percentage in one row does not mean that app is better. This page says nothing about speed.

## Right and wrong

| App | Right | Wrong | Tries | Test | Who ran it |
|:--|--:|--:|--:|:--|:--|
| **Astro 0.9.0** | 93% | 7% | 28 | 28 everyday spoken requests on a simulated Mac | We did |
| **Freefall** with `gpt-6-luna` | 87% | 13% | 30 | [Its own test tasks](https://theneuralfeed.com/tool-guide/freefall-voice-desktop-agent-2026) | Freefall |
| **Freefall** with `claude-haiku-5.5` | 87% | 13% | 30 | [The same](https://theneuralfeed.com/tool-guide/freefall-voice-desktop-agent-2026) | Freefall |
| **Freefall** with `gemini-3.1-flash-lite` | 67% | 33% | 30 | [The same](https://github.com/walidboulanouar/freefall) | Freefall |
| **NanoSkydive** with a local model | 83% | 17% | 24 | [8 web page tasks, 3 times each](https://besk.tech/articles/openai-skydive-local-alternative), after a fix by the tester. Before it: 25% right. | One reviewer |
| **FlashCUA** | 74% | 26% | 50 | [50 desktop tasks](https://cmu-l3.github.io/blog/2026/flashcua/), harder than ours | Its makers |

**No numbers for right and wrong found for:** Opensky and DeskDive as whole apps, Claude computer use in the Claude app, and Gemini for Mac.

## More about Astro's tests

All with a real AI, `gpt-6-luna` through a ChatGPT plan. The spoken words and the Mac were simulated.

| Test | Version | Right | Wrong | Tries |
|:--|:--|--:|--:|--:|
| 28 everyday spoken requests | 0.9.0 | 93% | 7% | 28 |
| 14 harder requests, 3 times each | A build shortly before 0.9.0 | 76% | 24% | 42 |
| 16 tasks, 3 times each | 0.8.0 | 90% | 10% | 48 |

- The 28 requests ran once.
- Two kinds of request failed every time in the harder test: writing a new note while the app is busy, and “make a note that says … and switch to dark mode”.
- **Not tested:** real apps, a real voice, and any AI other than the ChatGPT plan.

## What you get

“Not stated” means we did not find it on the project's own pages.

| | Price | Runs on | AI | Open source | Works while you talk |
|:--|:--|:--|:--|:--|:--|
| **Astro 0.9.0** | Free, plus the AI you connect | macOS 14 or later, Apple and Intel | ChatGPT plan, OpenAI, Claude, Gemini, OpenRouter, local models, others | Yes, MIT | A simple first step, yes. The rest starts at a pause. |
| **Freefall** | Free, plus the AI | macOS 14 or later on Apple chips. Windows and Linux as previews. | Most services, ChatGPT plan, local models | Yes, MIT | Yes, by its own description |
| **Opensky** | Free, plus the AI | Mac with Apple chip, Windows, Linux | ChatGPT plan, Gemini, OpenAI, OpenRouter, local models, others | Yes, MIT | Live mode sends voice and screen all the time. Acting early is not stated. |
| **DeskDive** | Free, plus the AI | Mac, Windows, Linux | Most services, local models | Yes, MIT or Apache 2.0 | Not stated |
| **Claude computer use** | Claude Pro, Max or Ultra. Beta for Team and Enterprise. | Mac and Windows | Claude | No | No voice mentioned |
| **Gemini for Mac** | Google AI Plus, Pro or Ultra at its launch, in the US | macOS 15 or later on Apple chips | Gemini | No | No voice mentioned |

Astro's connections other than the ChatGPT plan have not been tried with a real key.

## How these numbers were collected

- We ran Astro's tests ourselves. The test files are not in this repository.
- The other numbers come from the linked pages, read on December 23, 2026, some of them as copies a few days old. These projects change daily.
- We did not run any of the alternatives ourselves.
- Found a mistake or a newer number? Please open an issue with a link.
