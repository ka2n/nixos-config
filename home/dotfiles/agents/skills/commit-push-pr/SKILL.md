---
name: commit-push-pr
description: Publish requested changes as a GitHub pull request and verify the result.
---

## Outcome

Identify the intended base and use a distinct feature or stack branch for the PR head before committing or pushing. Use the `commit-push` criteria to publish the requested changes and create or update their PR. Open or update the PR once the branch is published so PR-triggered checks can run.

## Acceptance

Verify the PR's head, base, and scope. Apply the shared GitHub instructions for the description, figure, and CI. Include relevant user-supplied references. Return the PR URL and any unresolved checks.
