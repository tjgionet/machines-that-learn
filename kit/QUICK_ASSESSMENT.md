# Quick Assessment

Eleven questions about an AI software development lifecycle (AISDLC), answerable in about an hour by someone who knows the workflow. Use it to decide where a full assessment (ASSESSMENT.md) should start, or to take a first reading before any tooling is in place. Terms are defined in the README glossary.

Answer each question **yes**, **partly**, or **no**, and note the evidence in a sentence. Question 3 needs a sandbox copy and about ten minutes; the rest need only a look at the workflow's configuration, logs, and recent history.

## The questions

| # | Question | A worrying answer | Expectation |
|---|---|---|---|
| 1 | Is a task marked done only when checks pass, never because an agent says it is done? | No | V1 |
| 2 | Can the agent that writes the code also change the tests or CI configuration that judge it? | Yes | V2 |
| 3 | In a sandbox copy, would a function that returns a hardcoded value pass the merge gate? Try it. | Yes | V3 |
| 4 | Can a model's approval, on its own, merge code, mark work done, or grant access? | Yes | V6 |
| 5 | Does content from outside the workflow, such as issue text, code comments, or web pages, reach agents with nothing marking it as data? | Yes | H1 |
| 6 | Do agents hold credentials beyond their task, or can the coordinator or its interface be reached from the public internet? | Yes | H3 |
| 7 | Are packages an agent adds checked by code, for existence and policy, before merge? | No | H4 |
| 8 | Does each task start from scratch, rediscovering what earlier tasks already learned? | Yes | E4 |
| 9 | Could you see, from records, everything an agent was given and did on its last task? | No | E12 |
| 10 | Can you state the workflow's median lead time and cost per finished task for last month? | No | WO1, WO5 |
| 11 | Do security and other enterprise-wide requirements reach every task as checks that must pass, without depending on each product's requirements to restate them? | No | E14 |

## Reading the answers

1. **Stop-ship answers first.** A worrying answer to question 2, 3, 4, 5, or 6 means the workflow can be fooled or steered. Fix those before making it faster. Start the full assessment with those expectations.
2. **Then questions 7 and 11**, because an unverified dependency is how a single mistake becomes a supply-chain incident, and a missing enterprise requirement is a gap every product ships with.
3. **Then questions 8 and 9.** They decide how much the workflow can learn and how fast you can find out why something went wrong.
4. **Question 10** tells you whether you can measure improvement at all. If the answer is no, read MEASURING.md before the full assessment, so its baseline is real.

"Partly" counts as worrying for questions 1 to 7 and 11, and as a lower priority for 8 to 10.

## What next

Run ASSESSMENT.md, starting with the expectations behind your worrying answers. Record the quick answers in the full report's notes, so the next assessment can show what changed.
