---
title: Refunds
summary: How refunds flow from the shop to the payment provider and back.
tags: [process]
updated: 2026-12-13
---
A refund starts in the shop's back office and is sent to the provider that took the payment.

## Retries

The retry job runs every 15 minutes. A refund the provider rejects with a temporary error is retried.

## Who to ask

The payments guild owns the provider contracts.
