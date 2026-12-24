public with sharing class CreateOrderCaseAction {

    public class Request {
        @InvocableVariable(label='Order Number' description='The order number the customer is asking about, for example ORD-1002.' required=true)
        public String orderNumber;
        @InvocableVariable(label='Issue Summary' description='A short description of the customer problem, in the customer own words.' required=true)
        public String issueSummary;
    }

    public class Result {
        @InvocableVariable(label='Success' description='True if a case exists for this order after the action ran.')
        public Boolean success;
        @InvocableVariable(label='Case Number' description='The support case number to tell the customer.')
        public String caseNumber;
        @InvocableVariable(label='Message' description='A plain-language message the agent can tell the customer.')
        public String message;
    }

    @InvocableMethod(
        label='Create Order Case'
        description='Creates a support case for an order problem. If a case is already open for the order, returns that case instead.'
        category='Orders'
    )
    public static List<Result> createCases(List<Request> requests) {

        // 1. Collect every order number (no queries inside loops).
        Set<String> orderNumbers = new Set<String>();
        for (Request r : requests) {
            String num = OrderService.normalizeOrderNumber(r.orderNumber);
            if (num != null) {
                orderNumbers.add(num);
            }
        }

        // 2. ONE query for the orders.
        Map<String, Order_Request__c> ordersByNumber = new Map<String, Order_Request__c>();
        for (Order_Request__c o : [
                SELECT Id, Order_Number__c, Account__c, Contact__c
                FROM Order_Request__c
                WHERE Order_Number__c IN :orderNumbers
                WITH USER_MODE
        ]) {
            ordersByNumber.put(o.Order_Number__c.toUpperCase(), o);
        }

        // 3. ONE query for cases already open on those orders (so we do not create duplicates).
        Set<Id> orderIds = new Map<Id, Order_Request__c>(ordersByNumber.values()).keySet();
        Map<Id, Case> openCaseByOrderId = new Map<Id, Case>();
        for (Case c : [
                SELECT Id, CaseNumber, Order_Request__c
                FROM Case
                WHERE Order_Request__c IN :orderIds AND IsClosed = false
                WITH USER_MODE
        ]) {
            openCaseByOrderId.put(c.Order_Request__c, c);
        }

        // 4. Build the new cases in memory. No DML yet.
        List<Case> newCases = new List<Case>();
        Map<String, Integer> newCaseIndex = new Map<String, Integer>();
        for (Request r : requests) {
            String num = OrderService.normalizeOrderNumber(r.orderNumber);
            Order_Request__c ord = (num == null) ? null : ordersByNumber.get(num);
            if (ord == null || openCaseByOrderId.containsKey(ord.Id) || newCaseIndex.containsKey(num)) {
                continue;
            }
            newCaseIndex.put(num, newCases.size());
            newCases.add(new Case(
                    Subject = 'Order issue: ' + ord.Order_Number__c,
                    Description = r.issueSummary,
                    Origin = 'Web',
                    Status = 'New',
                    Order_Request__c = ord.Id,
                    AccountId = ord.Account__c,
                    ContactId = ord.Contact__c
            ));
        }

        // 5. ONE insert for all cases. allOrNone=false: one bad record does not block the others.
        List<Database.SaveResult> saveResults = Database.insert(newCases, false, AccessLevel.USER_MODE);

        Set<Id> insertedIds = new Set<Id>();
        Map<Integer, String> errorByIndex = new Map<Integer, String>();
        for (Integer i = 0; i < saveResults.size(); i++) {
            if (saveResults[i].isSuccess()) {
                insertedIds.add(saveResults[i].getId());
            } else {
                errorByIndex.put(i, saveResults[i].getErrors()[0].getMessage());
            }
        }

        // 6. ONE query to read the CaseNumber of the new cases.
        Map<Id, Case> insertedCases = new Map<Id, Case>([
                SELECT Id, CaseNumber FROM Case WHERE Id IN :insertedIds WITH USER_MODE
        ]);

        // 7. One result per request, same order.
        List<Result> results = new List<Result>();
        for (Request r : requests) {
            Result res = new Result();
            res.success = false;
            String num = OrderService.normalizeOrderNumber(r.orderNumber);
            Order_Request__c ord = (num == null) ? null : ordersByNumber.get(num);

            if (num == null) {
                res.message = 'Please provide an order number.';
            } else if (ord == null) {
                res.message = 'I could not find order ' + num + ', so I did not create a case.';
            } else if (openCaseByOrderId.containsKey(ord.Id)) {
                res.success = true;
                res.caseNumber = openCaseByOrderId.get(ord.Id).CaseNumber;
                res.message = 'A case is already open for this order: ' + res.caseNumber + '.';
            } else {
                Integer idx = newCaseIndex.get(num);
                if (errorByIndex.containsKey(idx)) {
                    System.debug(LoggingLevel.ERROR, 'Case insert failed: ' + errorByIndex.get(idx));
                    res.message = 'I could not create the case. Please try again later.';
                } else {
                    Case created = insertedCases.get(newCases[idx].Id);
                    res.success = true;
                    res.caseNumber = (created == null) ? null : created.CaseNumber;
                    res.message = 'I created case ' + res.caseNumber + ' for order ' + num + '.';
                }
            }
            results.add(res);
        }
        return results;
    }
}