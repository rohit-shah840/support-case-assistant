# Architecture

```mermaid
flowchart LR
    C([Customer]) --> A[Agentforce agent<br/>Order Support subagent]
    A -->|Check Order Status| CO[CheckOrderAction]
    A -->|Create Order Case| CC[CreateOrderCaseAction]
    CO --> S[OrderService]
    S -->|Named Credential<br/>Order_API| API[(Mock order API<br/>JSON on GitHub)]
    CO -->|sync status| OR[(Order_Request__c)]
    CC --> CASE[(Case)]
    CASE -->|new Case with order| F[Record-triggered Flow<br/>High priority + Order Support queue]
    LWC[LWC orderStatus<br/>on Case page] --> S
```