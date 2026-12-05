---
name: ask
description: "Interviews you in rounds of questions, on the topic you name or on what the conversation left open, then sums up your answers."
model: opus
disable-model-invocation: true
---

# Ask

`/ask [prompt]`: the prompt, when there is one, says what to ask about, and may say how (how many
questions, what to cover, what to leave out); it wins over this file on what and how to ask, never
on this: the skill only asks, edits no file and runs nothing but reads.

## 1. Find the questions

Where `.claude/local/ask.md` exists in this project, read it first; it wins on conflict.

With a prompt, the topic is the prompt's. Without one, the topic is what the conversation has left
to the user: the open decisions, the guesses made so far, the things said but never settled, the
next step that depends on the user's choice.

Work out what the user has to decide or tell you, and what you would otherwise have to guess. Read
only the files, code or docs the topic names, inside this project, so every question carries its
context and none asks what a read would answer. Never ask what the conversation already settled.

## 2. Ask in rounds

Each round is one `AskUserQuestion` call of up to four questions, the most consequential first.

Each question follows the question format in `CLAUDE.md` (Writing). The user can always type an
answer of their own, or ask for more.

After each round, read the answers. The next round asks the follow-ups they opened, then what is
left. Stop when the prompt's ground (with no prompt, the conversation's open points) is covered and
no answer opened a new question, or when the user says stop.

A panel that comes back "the user sent a message instead" was not answered: take the message as the
answer to whatever it settles, then ask the rest once more. A second dismissal, or no panel at all: ask
the remaining questions in text as `CLAUDE.md` (Writing) says, which ends the turn on one sentence
ending in `?`, with no sum-up. When the user answers them on a later turn, the sum-up follows then,
covering every question of the session, those answered in panels included. This text path follows
`CLAUDE.md` (Writing); a message sent while a panel is open dismisses the panel with its questions
unanswered, which does not override it.

## 3. Sum up

Once every question has an answer or the user said stop, one line per question, in the order
asked:

    <the question, short> -> <the answer, or "unanswered">

"unanswered" is a question the user's stop left unasked, or one a reply passed over.

Then one sentence on what the answers settle, if they settle something. Nothing is written to a
file: `/save` and `/decide` record what should last.
