# ARCHITECTURE.md — ARES Protocol

## 1. System Architecture

The first question I asked when designing ARES was simple: what is the most dangerous thing a treasury system can do wrong? Execute something it shouldn't. Everything I built flows from that.

The system is a pipeline. A proposer commits to a hash of their actions and posts a bond, then reveals the actual actions after a minimum delay. A council of approved signers produces EIP-712 signatures off-chain, and once the threshold is met, anyone can queue the proposal into the timelock. After the delay expires, anyone can trigger execution — but every call passes through the guard rail first.

I split concerns deliberately: proposal book stores state, council validates approvals, timelock enforces timing, guard rail enforces policy, and the treasury moves funds only when the timelock instructs it.

## 2. Module Separation

**AresProposalBook** manages the full proposal lifecycle — storing action hashes, tracking state transitions, and holding the proposer bond. The commit-reveal pattern prevents front-running and forces proposers to lock in their intent before the content is public.

**AresApprovalCouncil** is purely a signature validation module. It holds the approver list and threshold, validates EIP-712 signatures, and marks proposals approved. It cannot execute anything on its own. Membership and threshold changes require a full governance pass through the timelock.

**AresTimelock** is the orchestrator and the most critical contract. It is the only address the treasury trusts. It enforces the minimum delay, a grace period for stale proposals, and always calls the guard rail before execution. I kept logic centralized here because the blast radius of a bug is easier to reason about.

**AresGuardRail** is the policy layer. It maintains an allowlist of targets and selectors with per-asset daily spend limits on a rolling 24-hour window. ETH is tracked under `address(0)`.

**AresRewardsMerkle** handles contributor distributions via epoch-based merkle roots. Claims are one-time per index using a bitmap — scales to thousands of recipients without per-user storage.

**AresTreasury** holds assets and performs external calls. One privileged caller: the timelock.

## 3. Security Boundaries

The hardest boundary is around the treasury — no value moves without passing through the timelock and guard rail. Council changes also go through the timelock, so no member can quietly expand their own authority. The proposal book cannot self-advance state. A bootstrap seal permanently disables setup privileges after deployment.

## 4. Trust Assumptions

No system is trustless — it just redistributes trust. If an attacker controls `threshold` council keys, they can approve anything the guard rail allows, making conservative guard rail configuration critical. The `vetoGuardian` and proposal-book `guardian` are intentional trust surfaces for emergency response, but also censorship surfaces — a trade-off I accepted consciously. The guard rail is only as safe as its configuration, and `block.timestamp` is assumed to behave within normal EVM drift bounds.