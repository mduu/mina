---
created: 2026-12-13T10:24:00+01:00
id: 7k3m9pqa
title: Cap refund retries at three
due: 2026-12-16
estimate: 2h
flagged: true
order: a
run: true
---
Refunds are retried without a limit; twice that led to duplicate payouts. Cap the retries and alert on the third.

- [x] Find where the retry job is scheduled
- [ ] Cap the retries and add the alert
- [ ] Open the pull request
