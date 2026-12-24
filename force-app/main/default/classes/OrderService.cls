public with sharing class OrderService {

    // Statuses that mean the customer has a problem.
    private static final Set<String> PROBLEM_STATUSES = new Set<String>{
        'delayed', 'cancelled', 'lost', 'damaged', 'failed'
    };

    // What we return to callers (actions, LWC). Callers never see raw HTTP.
    public class OrderStatusResult {
        @AuraEnabled public String orderNumber;
        @AuraEnabled public String status;
        @AuraEnabled public Boolean found = false;
        @AuraEnabled public Boolean isProblem = false;
        @AuraEnabled public String message;
    }

    // Shape of the JSON the order API returns.
    private class OrderApiResponse {
        public String orderNumber;
        public String status;
    }

    // Trim and upper-case so "ord-1001 " and "ORD-1001" are the same order.
    public static String normalizeOrderNumber(String orderNumber) {
        return String.isBlank(orderNumber) ? null : orderNumber.trim().toUpperCase();
    }

    // Makes ONE callout. Does NO database work, so it is safe to call before DML.
    public static OrderStatusResult getOrderStatus(String orderNumber) {
        OrderStatusResult result = new OrderStatusResult();
        String num = normalizeOrderNumber(orderNumber);
        result.orderNumber = num;

        if (num == null) {
            result.message = 'Please provide an order number.';
            return result;
        }

        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:Order_API/' + EncodingUtil.urlEncode(num, 'UTF-8') + '.json');
        req.setMethod('GET');
        req.setTimeout(10000);

        try {
            HttpResponse res = new Http().send(req);
            Integer code = res.getStatusCode();

            if (code == 200) {
                OrderApiResponse parsed = (OrderApiResponse) JSON.deserialize(res.getBody(), OrderApiResponse.class);
                if (String.isBlank(parsed.status)) {
                    result.message = 'The order system returned no status for ' + num + '.';
                } else {
                    result.found = true;
                    result.status = parsed.status;
                    result.isProblem = PROBLEM_STATUSES.contains(parsed.status.toLowerCase());
                    result.message = 'Order ' + num + ' is ' + parsed.status + '.';
                }
            } else if (code == 404) {
                result.message = 'I could not find order ' + num + '. Please check the number.';
            } else {
                System.debug(LoggingLevel.ERROR, 'Order API HTTP ' + code);
                result.message = 'The order system had a problem. Please try again later.';
            }
        } catch (CalloutException e) {
            System.debug(LoggingLevel.ERROR, 'Callout failed: ' + e.getMessage());
            result.message = 'I could not reach the order system. Please try again later.';
        } catch (JSONException e) {
            System.debug(LoggingLevel.ERROR, 'Bad JSON: ' + e.getMessage());
            result.message = 'The order system sent data I could not read.';
        }
        return result;
    }

    // Used by the LWC on the Case page. Not cacheable: we want a fresh status every time.
    @AuraEnabled
    public static OrderStatusResult statusForCase(Id caseId) {
        if (caseId == null) {
            throw new AuraHandledException('Case Id is required.');
        }
        List<Case> cases;
        try {
            cases = [
                SELECT Order_Request__c, Order_Request__r.Order_Number__c
                FROM Case
                WHERE Id = :caseId
                WITH USER_MODE
                LIMIT 1
            ];
        } catch (QueryException e) {
            throw new AuraHandledException('You do not have access to this case or its order.');
        }

        if (cases.isEmpty() || cases[0].Order_Request__c == null) {
            OrderStatusResult none = new OrderStatusResult();
            none.message = 'This case has no linked order.';
            return none;
        }
        return getOrderStatus(cases[0].Order_Request__r.Order_Number__c);
    }
}