# Compare and decide

## The matrix

Rows: the jobs from phase 1 (the first one is the job the sentence names), then the fixed
rows below. Columns: the models. Every cell is **Strong**, **Partial** or **Weak** plus a
few words of why. A bare rating gives the requester nothing to disagree with.

Strong always means better for the user, including on the cost rows.

- **Strong**: does the job with nothing to work around.
- **Partial**: does it, but the user pays: an extra step, something hidden, a rule to learn.
- **Weak**: fails the job, or the cost blocks it.

Read a column top-down, not as a tally. Weak on the first job loses, whatever else it wins.

### Fixed rows

- **First run**: does a new user get from download to a pasted sentence without help?
- **Speed**: does anything add time between key release and paste, or make it feel slower?
- **Privacy you can see**: can the user always tell when the mic is on and what was sent?
- **Native feel**: would it pass as something Apple shipped? Any web habits?
- **Motion**: does anything that happens many times a day animate?
- **Build cost**: Strong uses SwiftUI/AppKit pieces we have; Partial adds a new view or
  window type; Weak needs a new AppKit primitive (non-activating panel, event tap, overlay
  across screens) or a new kind of network call.

```markdown
|  | <A> | <B> | <C> | <D> |
|---|---|---|---|---|
| **<job 1>** | Strong: … | Partial: … | | |
| <job 2> | | | | |
| First run | | | | |
| Speed | | | | |
| Privacy you can see | | | | |
| Native feel | | | | |
| Motion | | | | |
| Build cost | | | | |

**Pick:** <one model, or a hybrid: <part> from <A>, <part> from <C>>
**Wins on:** <rows>
**Serves worst:** <the job, and what it costs the user>
**Would change my mind:** <a fact or a number>
```

## Decision record

Lives in the working folder while the loop runs, then goes into the spec issue.

```markdown
## <Decision>, picked <yyyy-mm-dd> by <requester>
**Decided:** <one sentence someone can build from>
**Why:** <rows of the matrix, by name>
**Why not:**
- <Model>: <the row it lost on>
**Revisit when:** <something observable: a timing, a macOS release, a user complaint count>
**ADR:** <docs/adr/NNNN-… if it sets a lasting rule, otherwise "no, this record">

### Still open
- <question> → decided in the spec / drill
```

List every model under **Why not**. One left out gets proposed again next month.
