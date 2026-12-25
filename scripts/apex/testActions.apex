CreateOrderCaseAction.Request c = new CreateOrderCaseAction.Request();
c.orderNumber = 'ORD-1002';
c.issueSummary = 'My order is very late.';
List<CreateOrderCaseAction.Result> caseResults =
    CreateOrderCaseAction.createCases(new List<CreateOrderCaseAction.Request>{ c });
System.debug('CASE: ' + JSON.serialize(caseResults));

CheckOrderAction.Request r = new CheckOrderAction.Request();
r.orderNumber = 'ORD-1003';
List<CheckOrderAction.Result> checkResults =
    CheckOrderAction.checkOrders(new List<CheckOrderAction.Request>{ r });
System.debug('CHECK: ' + JSON.serialize(checkResults));
