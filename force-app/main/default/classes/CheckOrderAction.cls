public with sharing class CheckOrderAction {

    public class Request {
        @InvocableVariable(label='Order Number' description='The customer order number, for example ORD-1001.' required=true)
        public String orderNumber;
    }

    public class Result {
        @InvocableVariable(label='Order Number' description='The order number that was checked.')
        public String orderNumber;
        @InvocableVariable(label='Status' description='Current order status, for example Shipped or Delayed. Empty if the order was not found.')
        public String status;
        @InvocableVariable(label='Has Problem' description='True when the order is delayed, cancelled, lost or damaged and a support case should be offered.')
        public Boolean hasProblem;
        @InvocableVariable(label='Message' description='A plain-language message the agent can tell the customer.')
        public String message;
    }

    @InvocableMethod(
        label='Check Order Status'
        description='Looks up the current status of a customer order by its order number.'
        category='Orders'
    )
    public static List<Result> checkOrders(List<Request> requests) {

        // STEP 1: ALL CALLOUTS FIRST. Callouts are not allowed after DML in the same transaction.
        Map<String, OrderService.OrderStatusResult> apiResults = new Map<String, OrderService.OrderStatusResult>();
        for (Request r : requests) {
            String num = OrderService.normalizeOrderNumber(r.orderNumber);
            if (num == null || apiResults.containsKey(num)) {
                continue; // blank, or already looked up (no duplicate callouts)
            }
            if (Limits.getCallouts() >= Limits.getLimitCallouts()) {
                OrderService.OrderStatusResult tooMany = new OrderService.OrderStatusResult();
                tooMany.orderNumber = num;
                tooMany.message = 'Too many orders were checked at once. Please try again.';
                apiResults.put(num, tooMany);
            } else {
                apiResults.put(num, OrderService.getOrderStatus(num));
            }
        }

        // STEP 2: THEN DML. Keep our local Order_Request__c in sync with the live status.
        Map<String, Order_Request__c> localByNumber = new Map<String, Order_Request__c>();
        for (Order_Request__c o : [
                SELECT Id, Order_Number__c, Status__c
                FROM Order_Request__c
                WHERE Order_Number__c IN :apiResults.keySet()
                WITH USER_MODE
        ]) {
            localByNumber.put(o.Order_Number__c.toUpperCase(), o);
        }

        List<Order_Request__c> toUpdate = new List<Order_Request__c>();
        for (String num : localByNumber.keySet()) {
            OrderService.OrderStatusResult api = apiResults.get(num);
            Order_Request__c local = localByNumber.get(num);
            if (api.found && local.Status__c != api.status) {
                local.Status__c = api.status;
                toUpdate.add(local);
            }
        }
        if (!toUpdate.isEmpty()) {
            // One DML for all records. allOrNone=false: a sync failure must not break the answer.
            Database.update(toUpdate, false, AccessLevel.USER_MODE);
        }

        // STEP 3: Build one result per request, in the same order.
        List<Result> results = new List<Result>();
        for (Request r : requests) {
            Result res = new Result();
            String num = OrderService.normalizeOrderNumber(r.orderNumber);
            res.orderNumber = num;
            if (num == null) {
                res.hasProblem = false;
                res.message = 'Please provide an order number.';
            } else {
                OrderService.OrderStatusResult api = apiResults.get(num);
                res.status = api.status;
                res.hasProblem = api.isProblem;
                res.message = api.message;
            }
            results.add(res);
        }
        return results;
    }
}