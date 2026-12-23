# Changelog

Numbers were measured on a MacBook Air with Apple M5 and macOS 26.7.3. They only prove that it works there.

## 0.9.0

0.7.0 and 0.8.0 were not released on their own, so what they say below is new in this version too.

- **Auto mode is safer.** The one from 0.6.0, which went ahead by itself after 3 seconds, is gone. Now auto mode leaves out only small questions: a button without a name, typing in a terminal, a plain page you did not name. It asks and waits for your click before it sends, buys, deletes or shares, and before Return runs something in a terminal. It is off after the update, also if you had the old one on.
- **Bubbles keep their words.** After a simple request like "open Notes", the bubble was thrown away and a new, empty one took its place for half a second. Now it stays and changes its words.
- **Bubbles divide more smoothly, and can be read sooner.** An answer that arrived in pieces divided into a tiny empty card and its letters stood outside of it. Now the drop turns to its new size on the way, words are only seen on the card, and they begin while it still grows. In dark mode the drop begins in the color of the bar, and the card is a little lighter than before.
- Safer against tricks on the screen: text in a page can no longer pass for your words, a page can't have a made-up site opened with your text in the address, and nothing is chosen in a menu before Astro has read it.
- **It asks in more places.** Before Return sends in a chat on a web page, before the Delete key deletes a selected mail, event or photo, before "Move to" and "Bin" in a menu, before a repost or a bid, before an address whose name says that it does something, such as /unsubscribe, before a click on something inside a risky button, and in the terminal of a code editor.
- Nothing goes into a password field through the menu bar any more, so no Edit > Paste. AutoFill is not chosen while a password field is on the screen. Astro knows it by its name in common languages.
- A password you say after a pause or in another language stays out of the log.
- A key for "Another service" is used only for the address it was entered for. Enter it again if you change the address.
- **Bubbles sit at the spot they are about.** Next to the control, on the side that covers the least, with an arrow to it. Several bubbles about a list share one edge. Ask "where", "which button" or "circle it" and Astro draws a red ring around the control. Rings and arrows let every click through, and go when you scroll, click or change the window. They need a control the AI can name, so not a spot inside a photo or video.
- **No limit to the number of steps.** Astro used to stop after 40 looks at the screen. Now it goes on for as long as the work gets on. It still stops when it goes round in circles or when nothing new has come for a long time, and "stop" ends it at any time. The very same step, or only waiting or talking, 240 times in a row (600 times when you asked for all, every or a big number) ends too, because a page that changes by itself makes that look like progress. Known: two different steps in turn on such a page go on until you say "stop".
- Astro no longer quits when Codex ends at the wrong moment, no longer says "Working" for good after you let go of the shortcut and click the microphone twice, and sends a message of nothing but emoji once.
- **A message to two people reaches both.** Astro took the second one for a repeat and dropped it. It also no longer ends when it only read what you wanted to send.
- **It checks before it says "done".** Astro compares what you asked with the steps it did and with the screen. If a part is clearly missing, such as a switch that is still off or a message that was only opened, the AI is told once and does the rest or says honestly what is missing. Other requests cost no extra time.
- Selecting a whole text with Shift and then typing over it is now stopped like Cmd+A is, unless you asked for it.
- **A question sits next to the button it is about.**
- **A "no", "don't" or "wait" ends auto mode's shortcuts.** Astro then asks about small steps too, until you click Go ahead, switch auto mode off and on, or start Astro again.
- **It acts sooner while you talk.** "Scroll down" starts at the first short pause, and a sentence that is clearly complete goes to the AI earlier. "Stop" now also stops an older simple request, and a new request answers an old question with no.
- **Connect any AI.** OpenAI, Claude and Gemini can use their own computer use, and every other AI works in Astro's way. "Another service" takes addresses in the style of OpenAI or Claude and finds out which one it is, also for apps on this Mac such as LM Studio.
- The Connection page goes in four steps: pick an AI, paste a key or an address, pick a model, test it. If you don't know the models, it suggests one.
- **Test** now uses a made-up screen and says if the AI works, if it sees pictures, which way it controls the Mac and how fast its first step comes. You can pick the way yourself for each model. A way that did not work is never used.
- Steps from an AI's own computer use ask before send, buy, delete and share like all others.

Not tested: any service with a real key apart from the ChatGPT plan, bubbles over other people's apps, a real AI with auto mode and a real voice.

## 0.8.0

- **A new Astro replaces older ones.** When it starts, it quits older copies of itself, takes their place in Applications and moves them to the Trash. Nothing is deleted, and a newer copy is never touched.
- **No lost words.** When you paused, Apple's recognition started its text over and Astro forgot what you had said before. Now it keeps everything. The microphone also records from the first moment, not only once recognition is ready.
- **Names are heard better.** Recognition is told which names are likely: your open apps, the names in the window in front, then the other apps. Before, it got the first 99 apps of the alphabet.
- **It understands more.** The AI knows that words may be misheard, and gets the date and time, your open and installed apps, the text you selected, where your mouse is, where each control is on the screen, and the whole text you are working on. As before, all of this goes only to the AI you connected.
- **It finishes what it starts.** When the AI gives up early, Astro has it look again and think harder, once. It also checks once that typed text arrived, and that opening an app was not all you asked for. Longer requests get a plan that stays in view.
- **A message goes out once.** Astro no longer sends the same message twice when the first one is slow to show, and it no longer stops with a message typed but not sent. It still asks before each one.
- **New steps:** the menu bar of any app, double click and right click. They ask first like buttons do.
- Pages and apps get a moment to load before the AI looks, so it no longer takes an empty window for a broken one. An answer of the ChatGPT plan that does not begin is asked for again.
- "Open x code", "open Word" and "open trading view" find the app.
- After words such as "for", "with" or "called", Astro waits a little longer for the rest.

## 0.7.0

- **Bubbles are smooth.** macOS now plays the whole dividing movement by itself, so nothing Astro does meanwhile makes it stutter. A bubble gets its full size at once where the text is known, and letters fade in without moving a line.
- **A plainer look, closer to macOS.** No outlines, no color gradients and no light around bubbles, buttons and the bar. Cards are plain white or dark gray, the main button has your accent color, and glass is left to the bar.
- **Astro's pointer stays with you.** A small violet pointer follows yours from the start and grows while Astro listens or works. Switch it off on the Appearance page, which was called Bubbles.
- **"Now make it bold" works.** Astro remembers the last request for five minutes: what you asked, the steps it did and its last sentence. It is kept in memory only and goes to the AI with your next request. Changing the AI clears it.
- It asks before it presses "Replace", "Don't Save", "Overwrite", "Revert" and similar buttons in English, and before it goes to a button that sends, buys or deletes, because that can press it.
- A Codex that hangs is closed after 30 seconds and started again with the next request. A picture of the screen that never comes no longer holds up everything, and neither does an app that takes long to open.

## 0.6.0

What Astro says now sits at the spot it is about, written by a drop.

- **New look for what Astro says**. One drop writes the notes: it appears, uncovers the text from left to right while the card grows behind it, snaps off at the end, or flows on to the next note. A finished note is wiped away. With Reduce Motion a note simply appears. A note of one line is a pill, a longer one a plain card with larger text and a blue title. The × sits on the top left corner. The line under the bar is a gray pill with a stop button. A question is a black pill with its buttons in one row, next to the button it is about, and never waits for the drop.
- **Notes sit at the spot they are about.** Next to the control, on the side that covers the least, with an arrow to it. Several notes about a list share one edge. Ask "where", "which button" or "circle it" and Astro draws a red ring around the control. Rings and arrows let every click through, and go when you scroll, click or change the window. They need a control the AI can name, so not a spot inside a photo or video.
- **Auto mode**, on the Permissions page and in the bar's menu. Off until you switch it on. Then Astro shows a risky step for 3 seconds, with a ring that runs down, and goes ahead by itself. Click Not now, talk or press Esc twice to stop it. A "no", "don't" or "wait" before the question counts too. After that, it waits for your click every time, until you click Go ahead once. Password fields and the "never look at" list stay off limits. Activity shows which steps auto mode approved. In auto mode nobody checks what a web page or email talked the AI into.
- Quicker answers with the ChatGPT plan: one conversation for each request instead of one for each question, and the AI no longer stops in the middle to look for tools. Steps it repeats after a break run once. An answer that only sends blank lines ends.
- Astro no longer selects a whole text and types over it or deletes it on its own. When you asked for that, it asks first. Text it wrote itself for the same request is left out.
- Astro asks before it presses send, buy, delete, share, allow or sign-out buttons in 33 languages, not only in English. A button in letters it has no words for is asked about too.
- Return in an email or street address field asks when the page has a risky button. Before, any field called "address" counted as a search.
- In a browser that is not in English, an address typed into the address bar is checked like one in English.
- A web address with a long number is asked about, also when it is spoken. It used to open while you were still talking.
- On a small screen with a wide text field in the middle, an answer card could cover the field you type in. The cards now split up when that keeps the field free.
- Known: this covers common words, not every way a shop can name a button. Some words mean both "OK" and "accept", as in Spanish and Korean, so Astro asks there more often. In Bengali, Tamil, Georgian and other scripts it has no words for, it asks about every button.
- Known: after a whole text is selected, Astro asks before it types over it or deletes it, but not yet before it pastes over it or presses Return. A ring can stay for a moment when a page changes by itself.

Tested with stand-in apps and a stand-in AI: 154 core tests, 24 tests of the bar, notes and auto mode, and 11 of the 14 whole tasks of the test bench. The other 3 (a message, the weather, a correction) wait for more answers of the stand-in AI. No first step got slower (estimated).

Not tested: notes, arrows and rings over other people's apps, in full screen or on a second display, VoiceOver, Reduce Motion, real mouse clicks, auto mode with a real AI and a real voice.

## 0.5.0

Astro talks to you in bubbles on the screen, no longer in the field where you type.

- **Four kinds of bubble.** One line under the bar for what it is doing. Answers: a pill for one sentence, up to four cards for more. Questions with "Go ahead" and "Not now", where only your click is a yes. Problems with an orange edge, what went wrong and what you can do.
- **The bar** shows the state, the text field and the buttons, nothing else.
- **Answers appear while the AI writes them.** Only its words do. Every other command still waits until it is complete.
- **They stay out of the way.** Cards go beside the window in front if there is room, otherwise under the bar. They keep off the field in use and the control Astro is about to press, never take the keyboard, and step aside for Astro's own clicks and scrolling. If a field fills the whole screen, something of it gets covered. Questions are never cut off, so their buttons are always there.
- **Time to read.** At least 6 seconds and longer for more words. They wait while the mouse is over them, while you talk and while Astro works. Old cards leave one after another when the next answer comes.
- Hold the mouse over a bubble to copy, pin or close it. **Show Last Answer** in the bar's menu brings it back. Answers are kept in memory only. Activity still has every step and every failure, but no longer the last sentence of a finished request.
- New page **Bubbles**: text size, light, dark or automatic, and the line under the bar on or off. "Make the text bigger" works by voice while an answer is on the screen and Astro is not working, "make your text bigger" at any time.
- Text is shown as plain text, without links, and nothing is loaded from the web.
- Before Astro scrolls, its own windows get out of the way.

Tested with stand-in apps and a stand-in AI: 121 core tests, 12 tests of the bar and bubbles, and 11 of the 14 whole tasks of the test bench. The other 3 (a message, the weather, a correction) wait for more answers of the stand-in AI. A practice build took pictures of every kind of bubble in light and dark, and four faults seen in them were fixed. On the bench no first step got slower (estimated).

Not tested: bubbles over other people's apps, in full screen, on a second display or beside a notch, with VoiceOver, with Reduce Motion, with a real AI or a real voice, and real mouse clicks and hovering.

## 0.4.1

Astro no longer goes back and forth or gets stuck in the ways seen in real use of 0.3.2.

- **It remembers what it read.** The newest text of each other window stays with it until the request is done, and it can note facts it only sees in a picture. All of that lives in memory only. Password fields and "never look" apps are left out.
- **It notices loops.** When steps repeat and nothing new comes of them, the AI is told once. If it happens again, Astro stops and says what it kept repeating.
- **It does not fight you for the screen.** When you switch apps, or use the mouse or keyboard for 10 seconds, it shows "Paused while you use your Mac" with a Continue button. Talking to it also lets it go on. Waiting uses up no steps.
- **Speech restarts it less often.** Long sentences no longer end with "too many steps". Once it has done a step, it asks the AI again only when your new words add something. "No", "wait", "stop", "sorry" and "actually" only throw work away when they are real corrections, not in "there is no school today" (English only). After a pause, the second half counts as part of the same request, and after "and", "then" or "to" it waits up to 3.4 s for more.
- **It says when it can't see.** Accessibility is checked when you start talking. Without Screen Recording it says so, with a button to the setting, and the AI is told that there is no picture.
- **Cut-off typing is not repeated.** The AI hears how much was typed, and Astro types only the rest.
- After "Not now", the question goes away at once.
- Activity also shows: picture sent or not, why Astro stopped reading each answer, missing permissions, who switched the app, and when a loop was noticed.
- New test bench: whole tasks on a simulated Mac, with speech at speaking speed.

Tested with stand-in apps and a stand-in AI: 98 core tests, 4 tests of the bar, and 9 of the 13 whole tasks of the test bench. The other 4 (a message, the weather, Wikipedia, a correction) wait for new answers of the stand-in AI. On the bench no first step got slower (estimated).

Known issues
- Switching apps with a trackpad swipe within 3 seconds of a step by Astro may count as Astro's own switch, so it does not pause.
- Without a picture and without readable changes, Astro takes five equal steps in a row for a loop.

Not tested: any of this on real windows, with a real AI, a real voice or without Screen Recording in the running app. macOS has not given Astro its permissions on the Mac it is built on.

## 0.4.0

New
- **Activity** keeps one entry per request: what Astro heard, which app it saw, how long the AI took, every step, and the exact reason when something failed. Copy, export or delete it. It stays on your Mac for 14 days. It holds what you said and window names, but no pictures and not what Astro typed. Spoken passwords and keys are hidden where Astro can tell them apart.
- **Never look at**: password managers and many well-known banks are on this list, and you can add apps, sites and window names. Astro reads nothing there and takes no picture. For sites this works in the known browsers, and depends on the browser telling the page's address.
- In browsers, pictures for the AI no longer show windows behind the front one.
- **Pause** in the bar and in the menu.
- A new pointer: a curved path, a short trail, and its own look for typing, scrolling, waiting and blocked.

Safer
- Asks before pressing a button that has no name, or whose name sits inside it, as on many web pages. 0.3.1 pressed those without asking.
- Asks before opening most web addresses you did not name, also when it would be typed into a browser's address field.
- Asks before Return when a risky button, such as "Subscribe", might be pressed by it.
- Every question 0.3.1 asks is still asked: on 300,000 random screens, none of its 130,141 questions and refusals was lost.
- When a step that sends, buys or deletes shows no effect, it is not repeated. Astro asks every time before such a step.

More reliable
- Before a click, it checks what is on top the way macOS does, floating bars included. It moves its own bar away, presses the control directly, or says what is in the way.
- After a click, it checks whether anything changed. If not, it looks at the screen again before going on, where 0.3.1 went on blindly. That can cost an extra answer from the AI.
- Says so when the AI is slow, and asks again when the AI was busy or offline and no step had been done. After 2 silent minutes it gives up.

Before and after
| | 0.3.1 | 0.4.0 |
|---|---|---|
| Pointer, median move | 187 ms | 142 ms |
| Pointer, slowest move | 269 ms | 169 ms |
| Processor use in the pointer test, screen recording included | about 15% | about 6.5% |
| Automatic tests | 20 | 75 |

Known issues
- Some sites get one question too many, for example when you use a nickname for them.
- A password said after a pause ("my password is", pause, the word) is not recognized as one and stays in the log.
- Clicks and speech need permissions that this Mac had not given, so see below.

Not tested
- Clicks in real apps, the stuck click fix included. The cause was shown (0.3.1 cannot see floating bars), but no stuck click was reproduced and the fix has not run on real windows.
- Talking to Astro, and requests to a real AI.
- The ten practice tasks.

## 0.3.2

- The ChatGPT plan no longer answers that it is read-only.
