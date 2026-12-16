---
name: debate
description: Evaluate a question with several competing opinions. Spawns one advocate per opinion, has them build their case and rebut each other, then an independent judge verifies the claims and writes the verdict; ends with an artifact (key points, pros and cons, verdict). Use when the user says "/debate", "debate this", "advocate and judge", "weigh these opinions", "A vs B, who is right", "compare these options". Trigger - /debate.
user-invocable: true
argument-hint: "<question> | opinion A | opinion B [| opinion C ...]"
---

# /debate: advocates, rebuttals, judge, artifact

You are the orchestrator, not a participant. You do not argue, you do not judge, you do not
rewrite the cases: you pass texts between agents and lay them out at the end. Output to the user
in the user's language.

## Step 0: input

You need one question and 2 to 5 opinions. If the arguments do not make them clear, ask once, with
your client's choice widget if it has one (e.g. `AskUserQuestion` in Claude Code), otherwise a
numbered list in one message: question, opinions, useful context (constraints, company, budget, links).
No further questions after that.

Give each opinion a short name (e.g. "Vendor A", "Vendor B", "Status quo").

## Step 1: opening cases (in parallel)

Start one general-purpose sub-agent per opinion, all at once, with no model override, if your
client supports sub-agents. Note the id each spawn returns, mapped to the opinion's name: you need
it to write back to that agent with its full context (in Claude Code: `Agent` with
`subagent_type: general-purpose`, then `SendMessage` with `to: <agentId>`). If your client has no
sub-agents, or cannot write back to one, play each advocate in turn in this session and keep each
case separate. Prompt:

```
You are the advocate of "<opinion>" on the question: "<question>".
Context: <user's context>.
The other opinions in the running: <list>.

Build the strongest possible case for your opinion. Do real research (web, docs, code if
relevant): every factual claim carries its source (URL or file:line). Do not invent numbers.

Return:
1. Thesis (2-3 sentences)
2. Numbered arguments (max 7), each with a source
3. Weak points of your opinion the opponent will use, and how you downplay them
4. The conditions under which your opinion loses
Stay available: you will receive the opponents' cases for your rebuttal.
```

Wait for all the cases. Do not summarize or correct them.

## Step 2: rebuttals

One round by default. With `--rounds N` run N (max 3).

Send each advocate the full cases of the others, all at once. Wait for each advocate's reply
to this message, not a late notice about its first turn (in Claude Code, ignore a late
`task-notification` and wait for the hand-back):

```
Here are your opponents' cases: <full cases>.
Rebut: for each opponent argument that matters, say whether it is false, exaggerated, true but
irrelevant, or true (admit it). With a source. Then name the strongest opponent argument and why
your opinion still holds. Max 400 words.
```

From the second round on, pass only the rebuttals of the last round.

## Step 3: judge

Start a new general-purpose sub-agent (or, without sub-agents, a fresh pass in this session),
not one of the advocates. Do not give it your preference
or your summary: only question, context, cases and full rebuttals.

```
You are the judge on the question: "<question>". Context: <context>.
Below are the opening cases and rebuttals of each advocate.

1. Independently verify the decisive factual claims (open the sources, look for
   confirmation). For each: confirmed / undocumented / false, with source.
2. Rate each argument of each advocate: solid / exaggerated / wrong, one line of reason.
3. Contradictions between advocates and who was right.
4. Verdict: which opinion wins for this context, with confidence (high/medium/low).
5. Conditions that would flip the verdict.
6. Concrete next step for the user.

<cases and rebuttals>
```

## Step 4: artifact

Write an HTML page in the scratchpad (`debate-<slug>.html`) and publish it as an artifact if your
environment supports it (`icon: scale`); otherwise leave the file and give its path. Content, in
this order:

1. **Verdict** at the top: winner, confidence, 2-3 sentences of reason, flip conditions.
2. **Pros and cons** per opinion, one column/card each; pros are the arguments the judge rated
   solid, cons are the weak points that came out in the rebuttals.
3. **Debate highlights**: 3-6 decisive exchanges (attack, rebuttal, who won it).
4. **Claim verification**: table of claim, judge's outcome, source.
5. Next step.

All the artifact's text comes from advocates and judge; you reorder and shorten, you add no thesis.

## Step 5: close in chat

Link to the artifact, verdict in one line, confidence, next step. No recap of the debate.
