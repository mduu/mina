#!/usr/bin/env python3
"""Write a made-up Mina container for screenshots and demos, dated around today.

    scripts/demo-data.py <folder>        # then: Mina --data-root=<folder> --demo-calendar

Everything in it is fictional: people, repositories, teams. The folder is replaced.
"""

import datetime as dt
import shutil
import sys
from pathlib import Path

if len(sys.argv) != 2:
    sys.exit(__doc__)
root = Path(sys.argv[1])
shutil.rmtree(root, ignore_errors=True)

now = dt.datetime.now().astimezone().replace(second=0, microsecond=0)
today = now.date()


def day(offset):
    return (today + dt.timedelta(days=offset)).isoformat()


def moment(offset, hour, minute=0):
    value = dt.datetime.combine(today + dt.timedelta(days=offset), dt.time(hour, minute)).astimezone()
    return value.isoformat()


def ago(minutes):
    return (now - dt.timedelta(minutes=minutes)).isoformat()


def write(path, front, body=""):
    lines = ["---"]
    for key, value in front.items():
        lines.append(f"{key}: {value}" if not isinstance(value, list) else f"{key}: [{', '.join(value)}]")
    lines.append("---")
    text = "\n".join(lines) + "\n" + (body.strip() + "\n" if body else "")
    file = root / path
    file.parent.mkdir(parents=True, exist_ok=True)
    file.write_text(text)


def raw(path, text):
    file = root / path
    file.parent.mkdir(parents=True, exist_ok=True)
    file.write_text(text.strip() + "\n")


HOST = "h7pc3m2a"
created = ago(60 * 24 * 3)

write("mina.md", {"format": 1, "theme": "terracotta", "done-retention-months": 4, "contexts": ["m9e2t4hb"]})

# Contexts
write("contexts/me-m9e2t4hb.md", {"id": "m9e2t4hb", "name": "Me"},
      "Senior engineer in the checkout team. Tools: gh, Claude Code, the monitoring dashboard. Short, factual answers.")
raw("contexts/work-c7w2k9pd.md", f"""
---
id: c7w2k9pd
name: Work
host: {HOST}
run:
  allowed: true
  tools: [Read, Grep, Glob, Edit, "Bash(git *)", "Bash(gh pr *)"]
  limit-minutes: 30
---
Work happens on the work MacBook. Pull requests stay drafts until I have looked at them.
""")
raw("contexts/checkout-k2v8w1rd.md", """
---
id: k2v8w1rd
name: Checkout team
repositories:
  - github: example/checkout-service
    working: true
  - github: example/shared-contracts
knowledge: [b9t4m6qz]
---
We own the checkout and the payment providers. Pull requests need one review from the team.
""")
write("contexts/home-h3n8v2qa.md", {"id": "h3n8v2qa", "name": "Home"},
      "Our flat, the car and the holidays. Prices in CHF.")

# Groups and lists
write("groups/work-w3b6n8qd.md", {"id": "w3b6n8qd", "title": "Work", "order": "a", "contexts": ["c7w2k9pd"]})
write("groups/private-p4t9k2mz.md", {"id": "p4t9k2mz", "title": "Private", "order": "b", "contexts": ["h3n8v2qa"]})
write("lists/checkout/_list.md",
      {"id": "q4n2c7xe", "title": "Checkout", "group": "w3b6n8qd", "order": "a", "contexts": ["k2v8w1rd"]})
write("lists/meetings/_list.md", {"id": "m8r3t6wa", "title": "Meetings", "group": "w3b6n8qd", "order": "b"})
write("lists/platform/_list.md", {"id": "p2n7f4xk", "title": "Platform", "group": "w3b6n8qd", "order": "c"})
write("lists/household/_list.md", {"id": "h6s2d9tb", "title": "Household", "group": "p4t9k2mz", "order": "a"})
write("lists/lisbon/_list.md", {"id": "n5b8m3tq", "title": "Trip to Lisbon", "group": "p4t9k2mz", "order": "b"})


def task(path, front, body=""):
    write(path, {"created": created, **front}, body)


# Checkout
task("lists/checkout/retry-refunds-7k3m9pqa.md",
     {"id": "7k3m9pqa", "title": "Cap refund retries at three", "due": day(0), "estimate": "2h", "flagged": "true",
      "order": "a", "run": "true"},
     """
Refunds are retried without a limit; twice that led to duplicate payouts. Cap the retries and alert on the third.

- [x] Find where the retry job is scheduled
- [ ] Cap the retries and add the alert
- [ ] Open the pull request
""")
task("lists/checkout/provider-timeouts-t4w8c2nd.md",
     {"id": "t4w8c2nd", "title": "Explain the provider timeouts from Friday", "due": day(-1), "estimate": "1h",
      "order": "b", "run": "true"},
     "Look at the dashboard and the logs of Friday afternoon and write a short summary for the team.")
task("lists/checkout/answer-review-r2d4f6ga.md",
     {"id": "r2d4f6ga", "title": "Answer the architecture review", "due": moment(0, 13), "estimate": "1h30m",
      "order": "c"})
task("lists/checkout/remove-old-events-e9x3k7mb.md",
     {"id": "e9x3k7mb", "title": "Remove the old checkout tracking events", "start": day(2), "due": day(4),
      "estimate": "3h", "order": "d", "run": "true"})
task("lists/checkout/update-contracts-w3c6v9pe.md",
     {"id": "w3c6v9pe", "title": "Update the payment contracts to v3", "due": day(3), "estimate": "4h",
      "order": "e", "run": "true"},
     "The providers' v3 schema adds `capture_mode`. Update `shared-contracts` and the checkout client.")
task("lists/checkout/onboarding-q7n2b5yc.md",
     {"id": "q7n2b5yc", "title": "Pair with the new team member on refunds", "due": day(1), "estimate": "1h",
      "order": "f"})

# Meetings: the weekly sync's note links to the demo calendar's "weekly" series.
task("lists/meetings/weekly-sync-w4p8s2ye.md",
     {"id": "w4p8s2ye", "title": "Weekly sync", "due": moment(0, 10), "order": "a"},
     "- [ ] Release plan for the refund fix\n- [ ] Hiring update\n- [ ] Who takes on-call over the holidays?")
raw_note = (root / "lists/meetings/weekly-sync-w4p8s2ye.md").read_text().replace(
    "order: a\n", f"order: a\nmeeting:\n  event: weekly\n  at: {moment(0, 10)}\n  title: Weekly sync\n  series: true\n")
(root / "lists/meetings/weekly-sync-w4p8s2ye.md").write_text(raw_note)

# Platform
task("lists/platform/upgrade-ci-c5g8j2kr.md",
     {"id": "c5g8j2kr", "title": "Move the CI runners to the new image", "due": day(6), "estimate": "2h",
      "order": "a"})
task("lists/platform/on-call-k9m3x5wd.md",
     {"id": "k9m3x5wd", "title": "Daily briefing", "order": "b"},
     "Write my briefing for today: meetings, what is due, what needs me, and the open pull requests of the team.")

# Private
task("lists/household/car-service-d4f6h8jc.md",
     {"id": "d4f6h8jc", "title": "Book the car service", "due": day(2), "order": "a"})
task("lists/household/tax-return-x2t5r8vh.md",
     {"id": "x2t5r8vh", "title": "Collect the documents for the tax return", "start": day(-2), "estimate": "2h",
      "order": "b"},
     "- [x] Salary statement\n- [ ] Pillar 3a certificate\n- [ ] Receipts for the home office")
task("lists/household/plants-g8p3w6zm.md",
     {"id": "g8p3w6zm", "title": "Water the plants", "due": day(0), "order": "c",
      "repeat": "{every: 3d, from: due}"})
task("lists/lisbon/flights-f3k9q2va.md",
     {"id": "f3k9q2va", "title": "Book the flights", "due": day(5), "flagged": "true", "order": "a"})
task("lists/lisbon/tram-a6m4k8sd.md",
     {"id": "a6m4k8sd", "title": "Find a place near the Alfama", "order": "b"})

# Inbox
task("inbox/coffee-f6h8k2me.md", {"id": "f6h8k2me", "title": "Buy coffee beans"})
task("inbox/idea-e5g7j9kd.md", {"id": "e5g7j9kd", "title": "A refund dashboard for support"})

# Knowledge
write("knowledge/checkout/_topic.md",
      {"id": "b9t4m6qz", "title": "Checkout", "summary": '"The checkout domain: payments, refunds, providers."',
       "tags": ["domain"]})
write("knowledge/checkout/refunds.md",
      {"title": "Refunds", "summary": "How refunds flow from the shop to the payment provider and back.",
       "tags": ["process"], "updated": day(-3)},
      """
A refund starts in the shop's back office and is sent to the provider that took the payment.

## Retries

The retry job runs every 15 minutes. A refund the provider rejects with a temporary error is retried.

## Who to ask

The payments guild owns the provider contracts.
""")
write("knowledge/checkout/providers.md",
      {"title": "Payment providers", "summary": "Which providers we use, their limits and timeouts.",
       "tags": ["system"], "updated": day(-8)},
      "Two card providers and one for invoices. Each has its own timeout; the checkout waits at most 8 seconds.")
write("knowledge/checkout/memory/refund-retries.md".replace("refund", day(-1) + "-refund"),
      {"date": day(-1), "source": "7k3m9pqa",
       "summary": "Refund retries are capped at three; more caused duplicate payouts."},
      "Found while looking at the duplicate payouts of last week.")

# Automations
write("automations/briefing-r5j8d2nw.md",
      {"id": "r5j8d2nw", "title": "Daily briefing", "task": "k9m3x5wd", "enabled": "true", "briefing": "true"})
raw_auto = (root / "automations/briefing-r5j8d2nw.md").read_text().replace(
    "enabled:", 'trigger:\n  cron: "30 7 * * 1-5"\nenabled:')
(root / "automations/briefing-r5j8d2nw.md").write_text(raw_auto)
raw("automations/pr-digest-p8d3g6vn.md", """
---
id: p8d3g6vn
title: Pull request digest
task: w3c6v9pe
trigger:
  cron: "0 16 * * 1-5"
enabled: false
---
""")

# The host and its runs
host = f"hosts/{HOST}"
raw(f"{host}/host.md", f"""
---
id: {HOST}
name: Work MacBook
last-seen: {ago(1)}
agents:
  - claude-code 2.1.345
max-sessions: 4
---
""")
raw(f"{host}/status/7k3m9pqa.md", f"""
---
task: 7k3m9pqa
state: needs-you
updated: {ago(4)}
session: 3f1c9a2e-0d4b-4c55-9a51-1f0e7b2c8d10
pull-request: https://github.com/example/checkout-service/pull/412
question: Alert the on-call person on the third failure, or only post to the team channel?
failures: 0
proposed-estimate: 3h
---
## Proposed steps

- [ ] Add a metric for refunds that gave up

## Notes

The retry job lives in `RefundRetryScheduler`; the cap fits into its existing back-off.
""")
raw(f"{host}/status/t4w8c2nd.md", f"""
---
task: t4w8c2nd
state: running
updated: {ago(2)}
session: 8a2d4f6b-1c3e-4a5b-8d7f-2e4c6a8b0d12
failures: 0
---
""")
raw(f"{host}/status/w3c6v9pe.md", f"""
---
task: w3c6v9pe
state: done
updated: {ago(40)}
session: 5c7e9a1b-3d5f-4b6a-9c8e-0a2b4c6d8e10
pull-request: https://github.com/example/shared-contracts/pull/87
failures: 0
---
## Notes

`capture_mode` added to the v3 schema; the checkout client sends `automatic` until the team decides otherwise.
""")
raw(f"{host}/runs/{day(0)}-0730-r5j8d2nw.md", f"""
---
automation: r5j8d2nw
task: k9m3x5wd
started: {moment(0, 7, 30)}
finished: {moment(0, 7, 32)}
state: done
---
**Good morning.** Four meetings today, the architecture review at 14:00 is the big one.

- **Needs you:** the refund retry cap asks how to alert on the third failure.
- **Due today:** the refund retries, the review answer (13:00) and the plants.
- **Overdue:** the provider timeouts from Friday — a session is on it.
- **Pull requests:** the v3 contracts are ready for your look.

About 4½ hours of planned work against 4 hours of free time: move the onboarding to tomorrow afternoon.
""")
raw(f"{host}/proposals/k4p7m2xa.md", f"""
---
topic: b9t4m6qz
kind: memory
title: Provider B's Friday timeouts
summary: Provider B times out during its announced maintenance window.
source: t4w8c2nd
date: {day(0)}
---
Provider B's timeouts on Friday came from its maintenance window (15:00–15:40); it is announced a week ahead on its status page.
""")

print(root)
