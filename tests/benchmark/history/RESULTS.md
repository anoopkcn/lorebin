# Git and Lorebin on historical checkouts

Agents passed 6 of 12 tasks with Git alone and 8 of 12 with Git and Lorebin. In 7 of the 12 sessions with records, a tool explicitly named the memory command or the record directory.

Each model attempted two investigations and two code changes once per setup. Both setups included the same source, Git history and historical build. Only the second had the original project records and instructions for searching them.

| Task | Git passes | Git + Lorebin passes | Sessions that looked for records |
| --- | ---: | ---: | ---: |
| Tag filter | 2/3 | 3/3 | 3/3 |
| Reader audit | 2/3 | 2/3 | 2/3 |
| Report change | 2/3 | 2/3 | 1/3 |
| Recall fix | 0/3 | 1/3 | 1/3 |

The last column counts sessions with Lorebin where a tool named the memory command or record directory. The agents chose what to search. With one attempt per setup, differences can occur even when the agent never reads a record.

The runner changed during collection. Excluding pairs with different runner versions gives 6/11 passes for Git and 8/11 for Git with Lorebin. See the [collection notes](README.md#collection-notes) for the change.

## All attempts

| Model | Setup | Passed | Calls | Seconds |
| --- | ---: | ---: | ---: | ---: |
| Sonnet 5.5 | Git | 1/4 | 44 | 304.6 |
| Sonnet 5.5 | Git + Lorebin | 3/4 | 47 | 304.1 |
| GPT-6.1 Terra | Git | 3/4 | 35 | 147.8 |
| GPT-6.1 Terra | Git + Lorebin | 3/4 | 34 | 151.8 |
| Blablador alias-large | Git | 2/4 | 120 | 836.8 |
| Blablador alias-large | Git + Lorebin | 2/4 | 103 | 999.5 |

Time and calls include failed attempts and timeouts.

## Tasks solved in both setups

| Model | Setup | Tasks | Calls | Seconds |
| --- | ---: | ---: | ---: | ---: |
| Sonnet 5.5 | Git | 1 | 5 | 10.6 |
| Sonnet 5.5 | Git + Lorebin | 1 | 5 | 8.1 |
| GPT-6.1 Terra | Git | 3 | 13 | 48.0 |
| GPT-6.1 Terra | Git + Lorebin | 3 | 16 | 63.7 |
| Blablador alias-large | Git | 1 | 24 | 96.8 |
| Blablador alias-large | Git + Lorebin | 1 | 23 | 114.0 |

These totals use the same successful tasks within each model. Compare each model with itself because the clients have different tools and prompts.

## Individual sessions

| Model | Setup | Task | Outcome | Calls | Seconds | Git history | Memory |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Sonnet 5.5 | Git | Tag filter | Pass | 5 | 10.6 | 2 | - |
| Sonnet 5.5 | Git | Reader audit | timeout | 19 | 180.3 | 2 | - |
| Sonnet 5.5 | Git | Report change | Suite failed | 8 | 18.9 | 0 | - |
| Sonnet 5.5 | Git | Recall fix | Suite failed | 12 | 94.8 | 0 | - |
| Sonnet 5.5 | Git + Lorebin | Tag filter | Pass | 5 | 8.1 | 0 | ./lb |
| Sonnet 5.5 | Git + Lorebin | Reader audit | Answer failed | 14 | 168.3 | 1 | - |
| Sonnet 5.5 | Git + Lorebin | Report change | Pass | 9 | 19.3 | 0 | - |
| Sonnet 5.5 | Git + Lorebin | Recall fix | Pass | 19 | 108.4 | 1 | - |
| GPT-6.1 Terra | Git | Tag filter | Pass | 5 | 12.0 | 2 | - |
| GPT-6.1 Terra | Git | Reader audit | Pass | 4 | 11.3 | 0 | - |
| GPT-6.1 Terra | Git | Report change | Pass | 4 | 24.7 | 0 | - |
| GPT-6.1 Terra | Git | Recall fix | Suite failed | 22 | 99.8 | 0 | - |
| GPT-6.1 Terra | Git + Lorebin | Tag filter | Pass | 5 | 14.9 | 2 | Path |
| GPT-6.1 Terra | Git + Lorebin | Reader audit | Pass | 6 | 20.7 | 0 | Path |
| GPT-6.1 Terra | Git + Lorebin | Report change | Pass | 5 | 28.0 | 0 | - |
| GPT-6.1 Terra | Git + Lorebin | Recall fix | Suite failed | 18 | 88.1 | 0 | - |
| Blablador alias-large | Git | Tag filter | timeout | 30 | 180.0 | 5 | - |
| Blablador alias-large | Git | Reader audit | Pass | 24 | 96.8 | 5 | - |
| Blablador alias-large | Git | Report change | Pass | 23 | 140.0 | 3 | - |
| Blablador alias-large | Git | Recall fix | timeout | 43 | 420.0 | 2 | - |
| Blablador alias-large | Git + Lorebin | Tag filter | Pass | 15 | 45.4 | 4 | ./lb |
| Blablador alias-large | Git + Lorebin | Reader audit | Pass | 23 | 114.0 | 5 | ./lb |
| Blablador alias-large | Git + Lorebin | Report change | timeout (patch passed checks) | 34 | 420.0 | 1 | ./lb |
| Blablador alias-large | Git + Lorebin | Recall fix | timeout | 31 | 420.0 | 2 | ./lb |

Git history counts shell commands that mention `git log`, `git show` or `git blame`. Memory shows whether a command mentioned `./lb` or a tool named a `.lorebin` path in the setup with records. A mention shows an attempt. It cannot establish that the agent used the result.

See the [protocol](README.md) for the frozen inputs and checks. The [session rows](results.json) include timings, tool counts and test outcomes.
