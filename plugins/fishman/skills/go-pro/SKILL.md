---
name: go-pro
description: Rewrite a task the way a top professional in its field would ask for it.
disable-model-invocation: true
argument-hint: "[the task, optional]"
---

Rewrite this task the way a top professional in its field would ask for it: $ARGUMENTS (if empty, the last task I gave you). Write it to the `fishman:context-engineering` standard, because that is how to prompt Claude.

Make it deeper, not bigger. Keep the deliverable I asked for. A professional starts from raw sources, uses the methods of the field, and says what would prove the result correct.

The rewrite asks. It doesn't answer. Leave out findings, lists and designs that the agent who runs the task should find out. That agent can look things up, and your guesses would limit it.

In the rewrite, let the agent settle with an experiment each choice that an experiment can settle. Leave the product and taste choices to me.

Give me only the rewritten task. Don't start it.
