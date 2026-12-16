---
task: 7k3m9pqa
state: needs-you
updated: 2026-12-16T10:20:00+01:00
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
