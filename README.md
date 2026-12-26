# AI Support Case Assistant

An Agentforce agent that checks order status for a customer and opens a support case when an order has a problem. Built on a Salesforce Developer Edition org with dummy data only.

[Demo video: 2 minutes](LINK_HERE)

## What it does
1. A customer asks the agent about an order.
2. The agent calls an Apex action that checks the status through a REST callout.
3. If the order has a problem (for example Delayed), the agent offers a case. It only creates one after the customer agrees.
4. A record-triggered Flow routes the new case to the **Order Support** queue with **High** priority.
5. Support staff see the live order status on the Case page through an LWC.

## Architecture
See [docs/architecture.md](https://github.com/rohit-shah840/support-case-assistant/blob/main/doc/architecture.md).

## What's inside
| Piece | Purpose |
|---|---|
| `OrderService` | Service layer: one place for the callout, parsing and error handling |
| `CheckOrderAction` | Invocable action for the agent. Callouts first, then DML |
| `CreateOrderCaseAction` | Invocable, bulkified, and idempotent (no duplicate open cases) |
| `OrderActionsTest`, `OrderCaseFlowTest` | `HttpCalloutMock`, failure paths, 200-record bulk tests, `runAs` security tests |
| LWC `orderStatus` | Live status on the Case page, using `@wire` and an imperative Apex call |
| Flow `Case_Route_Order_Cases` | Before-save routing: High priority and queue |
| Permission set `Order_Assistant` | Least-privilege access for the agent user |
| Named Credential `Order_API` | No hardcoded URLs or secrets in code |

## Design decisions
- **The AI decides, the code acts.** The agent chooses an action. Apex validates input, respects security and prevents duplicates.
- **Least privilege.** The agent runs as its own user with one permission set. Apex uses `WITH USER_MODE` and `AccessLevel.USER_MODE`.
- **Callouts before DML.** Avoids the "uncommitted work pending" error.
- **Idempotent case creation.** If the agent retries, the same open case is returned.
- **Flow for simple routing, Apex for callouts and logic.** The queue is looked up by API name, not by Id, so it works in any org.
- **The agent asks before writing.** The subagent instructions require customer consent before creating a case.

## Testing
- All Apex tests pass, with [X]% coverage on each class (run `sf apex run test --test-level RunLocalTests --code-coverage`).
- Covered: success, 404, 500, network failure, bad JSON, blank input, duplicates, 200-record bulk, callout-limit guard, and permission checks.

## Run it in your own org
1. `sf org login web --alias myOrg`
2. `sf project deploy start --source-dir force-app`
3. `sf org assign permset --name Order_Assistant`
4. `sf data import tree --files data/Order_Request__c.json`
5. In Setup, check the External Credential principal access, and the Named Credential URL (it points at this repo's `mock-api` folder)
6. Create the agent by following [docs/agent-setup.md](docs/agent-setup.md)

## Known limitations and next steps
- The agent does not verify customer identity. In production it should verify the customer, check that the order belongs to them, and pass a verified Contact Id into the actions.
- The order system is a mock (static JSON). Swapping in a real API only changes the Named Credential and authentication settings.
- No CI pipeline yet. Next step: a GitHub Actions workflow that runs the tests in a scratch org.
