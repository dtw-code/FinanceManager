# FinanceManager

**Private, on-device personal finance — it does the typing, the maths and the remembering for you.**

Most expense apps are a form with a chart on top. You log faithfully for nine
days, miss three, and the data stops being worth looking at. This one is built
around the places where that actually breaks down:

- **You don't log it.** Bank SMS and bank alert notifications are parsed into
  expenses on the phone, so money you spent shows up whether or not you
  remembered to type it in.
- **You don't want to type it.** Hold the orb, say *"spent 250 on lunch
  yesterday"*, and it becomes a real row — with a confirmation card before
  anything is written.
- **You can't read your own data.** Ask *"can I afford a ₹6,000 thing this
  week?"* and get an answer that subtracts your unpaid bills first, instead of
  a pie chart you have to interpret yourself.
- **You don't trust the answer.** Every rupee figure in an answer comes from a
  deterministic calculator the model called, never from the model's own
  arithmetic — and a grounding check pulls apart each answer to verify it.

It is a single-file local SQLite app. Your transactions live on your phone.

---

## What it's actually useful for

### Money you spent, without logging it
On Android, incoming bank SMS and bank-alert notifications are parsed by a
native listener (`SmsParser`, `BankAlertNotificationListenerService`) and
written straight into the same database the UI reads, with dedup indexes so a
message that arrives twice doesn't become two expenses. Imports land marked as
unreviewed, and the app can walk you through filing them — or the assistant
can propose categories for the whole backlog in one batch.

### A budget with a real yardstick
An overall monthly budget, a user-editable two-level taxonomy (groups →
tags), and a percentage target per tag. One `MoneyModel` answers "what is the
budget" and "what cash is expected" for every screen, with a deliberate
asymmetry: every unpaid bill due this month counts against you, while income
whose date has already passed unmarked is dropped. Both errors lean the same
way, so what's left to spend is never overstated.

### Bills and people, tracked as separate books
- **Recurring money, both directions** — rent, wifi, subscriptions, and
  recurring income, with day-before reminders and a subscription audit that
  annualises each one so ₹199/month reads as ₹2,388/year.
- **Borrow / lend** — who owes what, due dates, per-person credit scores from
  their actual repayment history, and a settlement calculator that nets
  mutual debts down to one payment.

Loans sit outside budget calculation entirely, in both directions. That's a
settled decision, not an oversight: a repayment landing is not spendable
budget.

### An assistant that can answer and act
A tool-calling agent over your own data, with more than thirty typed tools —
never raw SQL from the model:

| | |
| --- | --- |
| **Read** | query and aggregate expenses, budget status, trends, obligations calendar, unreviewed imports, duplicate candidates, anomalies, people and loan history |
| **Calculate** | safe-to-spend, affordability, what-if, annualise, repeat-purchase cost, break-even, savings plans, goal comparison, settlement |
| **Write** | create and update expenses, bills and loans; mark paid or settled; bulk retag; split an expense across people; merge duplicate people |

Every write shows the exact record first and waits for a yes. Every write is
logged to an audit table with enough information to reverse it, and **History**
in settings gives you an undo on each.

### Proactive, and switchable
Six notification kinds — morning summary, weekly review, loan reminders,
budget warnings, unfiled imports, month end — each individually switchable,
each with one notification id for all time so re-planning replaces rather than
stacks. A finance app that nags gets uninstalled.

---

## Privacy, concretely

| Claim | How it's kept |
| --- | --- |
| Your transactions stay on the phone | One local `sqflite` file. There is no backend and no account |
| Nothing leaves without a question | The agent reads your data only in response to a message you sent |
| You can see exactly what was sent | **Assistant privacy** shows the real request body that went out, not a description of it |
| Your API key is never in it | Header values are masked where the record is built |
| You can switch it off entirely | An on-device-only setting, plus `data_collection: deny` on every request |
| Voice never leaves the device | The platform recogniser hands back words; no audio is recorded or uploaded |

The assistant runs on a key **you** supply (OpenRouter, Anthropic-native
endpoint), defaulting to free open-weight models — so a conversation costs
nothing and no key ships in the APK. Entering one is optional: every screen,
every form, and auto-import work with no key and no network.

---

## How it's built

Flutter + Dart, Android and iOS, local `sqflite` (schema v7, additive and
idempotent migrations), native Kotlin for SMS and notification ingest.

```
lib/
  data/          one DB file, one data-access class + repository per feature
  models/        expense, loan, recurring, person, monthly money, agent types
  services/
    agent/       runner, tool registry, 5 tool families, write gate, grounding
      transport/ OpenRouter client, key store, request log, response parsing
    calculators/ deterministic money maths — budget, cost, goal, settlement
    nudges/      planner, service, local delivery
    speech/      on-device transcription behind a port
  widgets/       home, expenses, recurring, loans, chat, settings, charts
docs/            architecture flow, database schema, agent plan + roadmap
```

**The parts worth copying.** Arithmetic lives in Dart, not in tokens — the
model picks *which* calculation and explains the result, and never does the
sum. `grounding.dart` then extracts every figure from an answer and every
number from that turn's tool results and names the ones that don't match. The
test suite backs this: migrations run against a real SQLite engine on the
desktop VM via `sqflite_common_ffi`, and there are dedicated suites for the
adversarial cases, the failure modes, the schema conformance of every tool,
and the privacy surface end to end — where every test hides the same private
string, so a leak anywhere shows up as the same failure.

See [`docs/architecture_flow.md`](docs/architecture_flow.md) for the data
flow, [`docs/database_schema.md`](docs/database_schema.md) for every table and
migration, and [`docs/finance_agent_roadmap.md`](docs/finance_agent_roadmap.md)
for what was built in what order, and why.

---

## Run it

Needs the Flutter SDK ([install guide](https://flutter.dev/docs/get-started/install));
Dart comes with it.

```bash
git clone https://github.com/dtw-code/FinanceManager.git
cd FinanceManager
flutter pub get
flutter run
```

Run the tests — no device needed:

```bash
flutter test
```

The assistant is optional. To switch it on, go to **Settings → Assistant key**
and paste an [OpenRouter](https://openrouter.ai) key; the defaults are free
models. **Settings → Tool bench** lets you call any tool by hand and see the
raw result, which is the fastest way to understand what the agent is working
from.

On Android, auto-import asks for SMS and notification access the first time —
both are declinable, and everything else keeps working without them.

---

## Known gaps

Stated plainly, because a finance app that hides them is worse:

- **One-off income has nowhere to live.** Only recurring income is modelled,
  so a freelance payment or a refund can't be entered. An `income` table is
  the planned shape.
- **Paid recurring bills don't become expense rows**, so rent is invisible in
  totals, trends and charts.
- **Loans are all-or-nothing** — no partial repayment yet.
- **No merchant field**, so "how much on Swiggy" relies on title matching.
- The model's own answer quality is **graded by an eval suite but not yet
  against sustained real use**.

---

## Contributing

Pull requests welcome. Fork, branch, commit, push, open a PR. If you're
touching money maths, the calculator and its test come together — that's the
one rule the whole design rests on.

Issues and suggestions: [open an issue](https://github.com/dtw-code/FinanceManager/issues).
