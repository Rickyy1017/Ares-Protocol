# SECURITY (Write Like A Human)

You must rewrite this in your own words before submitting. Use this as a checklist.

## 1) What Can Attackers Try?

Write a simple list:
- Steal approver keys
- Replay signatures
- Execute before the delay
- Reenter during execution to try to bypass the timelock
- Claim rewards twice
- Drain the treasury by calling random contracts

## 2) What Stops Each Attack?

Write 1 short paragraph per topic:
- Reentrancy: what blocks it
- Replay: why old signatures stop working
- Cross-chain replay: what binds signatures to one chain/system
- Timelock bypass: what makes “execute early” fail
- Double claim: why the same index can’t claim twice
- Big drain: what the guard rail blocks (allowlist + limits)

## 3) What Still Might Go Wrong?

Be honest:
- If enough approvers get hacked, they can still approve bad actions
- If you allowlist a dangerous target, it becomes dangerous
- If the merkle root is wrong, claims are wrong

## 4) What Would You Monitor?

Write basic monitoring ideas:
- Alert on big queued payouts
- Alert on guard limit usage
- Alert on allowlist changes
