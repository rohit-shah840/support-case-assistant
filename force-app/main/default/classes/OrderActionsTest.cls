@IsTest
private class OrderActionsTest {

    // Counts how many times the mock API was called.
    private static Integer apiCalls = 0;

    // ---------- Fake order API ----------
    private class OrderApiMock implements HttpCalloutMock {
        private String mode;
        public OrderApiMock(String mode) {
            this.mode = mode;
        }

        public HttpResponse respond(HttpRequest req) {
            apiCalls++;
            if (mode == 'EXCEPTION') {
                throw new CalloutException('Simulated network failure');
            }
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            if (mode == 'SERVER_ERROR') {
                res.setStatusCode(500);
                res.setBody('{"error":"boom"}');
                return res;
            }
            if (mode == 'BAD_JSON') {
                res.setStatusCode(200);
                res.setBody('this is not json');
                return res;
            }
            // OK mode: read the order number from the URL, like the real API would.
            String num = req.getEndpoint().substringAfterLast('/').substringBefore('.json');
            String status = statusFor(num);
            if (status == null) {
                res.setStatusCode(404);
                res.setBody('{"error":"not found"}');
            } else {
                res.setStatusCode(200);
                res.setBody(JSON.serialize(new Map<String, String>{
                            'orderNumber' => num,
                            'status' => status
                }));
            }
            return res;
        }
    }

    private static String statusFor(String num) {
        if (num == 'ORD-1001') return 'Shipped';
        if (num == 'ORD-1002') return 'Delayed';
        if (num == 'ORD-1003') return 'Delivered';
        if (num.startsWith('ORD-2')) return 'Delayed'; // the 200 bulk orders
        return null; // everything else -> 404
    }

    // ---------- Test data ----------
    private static String userName(String tag) {
        return 'oa.' + tag + '.' + UserInfo.getOrganizationId() + '@example.com.test';
    }

    private static User buildUser(String tag, String alias, Id profileId) {
        return new User(
            Alias = alias, Username = userName(tag), Email = userName(tag),
            LastName = 'OrderTester ' + tag, ProfileId = profileId,
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles'
        );
    }

    @TestSetup
    static void setup() {
        Account acc = new Account(Name = 'Test Account');
        insert acc;
        Contact con = new Contact(LastName = 'Tester', AccountId = acc.Id);
        insert con;

        List<Order_Request__c> orders = new List<Order_Request__c>{
            new Order_Request__c(Order_Number__c = 'ORD-1001', Status__c = 'Shipped', Account__c = acc.Id, Contact__c = con.Id),
            new Order_Request__c(Order_Number__c = 'ORD-1002', Status__c = 'Processing'),
            new Order_Request__c(Order_Number__c = 'ORD-1003', Status__c = 'Delivered', Account__c = acc.Id, Contact__c = con.Id)
        };
        for (Integer i = 0; i < 200; i++) {
            orders.add(new Order_Request__c(
                    Order_Number__c = 'ORD-' + (2000 + i), Status__c = 'Open',
                    Account__c = acc.Id, Contact__c = con.Id
            ));
        }
        insert orders;

        Order_Request__c o1001 = [SELECT Id FROM Order_Request__c WHERE Order_Number__c = 'ORD-1001'];
        insert new List<Case>{
            new Case(Subject = 'Linked case', Origin = 'Web', Status = 'New', Order_Request__c = o1001.Id),
            new Case(Subject = 'Plain case', Origin = 'Web', Status = 'New')
        };

        // Two least-privilege users. User records are "setup" data, so they go in a runAs block.
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Profile p = [SELECT Id FROM Profile WHERE Name = 'Minimum Access - Salesforce' LIMIT 1];
            User withPerms = buildUser('with', 'oawith', p.Id);
            User withoutPerms = buildUser('without', 'oawout', p.Id);
            insert new List<User>{ withPerms, withoutPerms };
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = 'Order_Assistant' LIMIT 1];
            insert new PermissionSetAssignment(AssigneeId = withPerms.Id, PermissionSetId = ps.Id);
        }
    }

    private static CheckOrderAction.Request checkReq(String num) {
        CheckOrderAction.Request r = new CheckOrderAction.Request();
        r.orderNumber = num;
        return r;
    }

    private static CreateOrderCaseAction.Request caseReq(String num, String issue) {
        CreateOrderCaseAction.Request r = new CreateOrderCaseAction.Request();
        r.orderNumber = num;
        r.issueSummary = issue;
        return r;
    }

    // =====================================================
    // OrderService
    // =====================================================

    @IsTest
    static void service_shippedOrder_isNotAProblem() {
        Test.setMock(HttpCalloutMock.class, new OrderApiMock('OK'));
        Test.startTest();
        OrderService.OrderStatusResult r = OrderService.getOrderStatus(' ord-1001 '); // messy input on purpose
        Test.stopTest();

        Assert.areEqual('ORD-1001', r.orderNumber, 'Order number should be cleaned up');
        Assert.isTrue(r.found, 'Order should be found');
        Assert.areEqual('Shipped', r.status);
        Assert.isFalse(r.isProblem, 'Shipped is not a problem');
    }

    @IsTest
    static void service_delayedOrder_isAProblem() {
        Test.setMock(HttpCalloutMock.class, new OrderApiMock('OK'));
        Test.startTest();
        OrderService.OrderStatusResult r = OrderService.getOrderStatus('ORD-1002');
        Test.stopTest();

        Assert.isTrue(r.found);
        Assert.isTrue(r.isProblem, 'Delayed is a problem');
    }

    @IsTest
    static void service_unknownOrder_returns404Message() {
        Test.setMock(HttpCalloutMock.class, new OrderApiMock('OK'));
        Test.startTest();
        OrderService.OrderStatusResult r = OrderService.getOrderStatus('ORD-9999');
        Test.stopTest();

        Assert.isFalse(r.found);
        Assert.isNull(r.status);
        Assert.isTrue(r.message.contains('could not find'), 'Message was: ' + r.message);
    }

    @IsTest
    static void service_serverError_returnsFriendlyMessage() {
        Test.setMock(HttpCalloutMock.class, new OrderApiMock('SERVER_ERROR'));
        Test.startTest();
        OrderService.OrderStatusResult r = OrderService.getOrderStatus('ORD-1001');
        Test.stopTest();

        Assert.isFalse(r.found);
        Assert.isTrue(r.message.contains('had a problem'), 'Message was: ' + r.message);
    }

    @IsTest
    static void service_networkFailure_returnsFriendlyMessage() {
        Test.setMock(HttpCalloutMock.class, new OrderApiMock('EXCEPTION'));
        Test.startTest();
        OrderService.OrderStatusResult r = OrderService.getOrderStatus('ORD-1001');
        Test.stopTest();

        Assert.isFalse(r.found);
        Assert.isTrue(r.message.contains('could not reach'), 'Message was: ' + r.message);
    }

    @IsTest
    static void service_badJson_returnsFriendlyMessage() {
        Test.setMock(HttpCalloutMock.class, new OrderApiMock('BAD_JSON'));
        Test.startTest();
        OrderService.OrderStatusResult r = OrderService.getOrderStatus('ORD-1001');
        Test.stopTest();

        Assert.isFalse(r.found);
        Assert.isTrue(r.message.contains('could not read'), 'Message was: ' + r.message);
    }

    @IsTest
    static void service_blankOrder_makesNoCallout() {
        // No mock is set on purpose. If the code tried a callout, this test would fail.
        Test.startTest();
        OrderService.OrderStatusResult r = OrderService.getOrderStatus('   ');
        Test.stopTest();

        Assert.areEqual(0, apiCalls, 'No callout should happen for a blank order number');
        Assert.isFalse(r.found);
        Assert.isTrue(r.message.contains('Please provide'));
    }

    @IsTest
    static void statusForCase_linkedCase_returnsLiveStatus() {
        Case c = [SELECT Id FROM Case WHERE Subject = 'Linked case' LIMIT 1];
        Test.setMock(HttpCalloutMock.class, new OrderApiMock('OK'));
        Test.startTest();
        OrderService.OrderStatusResult r = OrderService.statusForCase(c.Id);
        Test.stopTest();

        Assert.isTrue(r.found);
        Assert.areEqual('Shipped', r.status);
    }

    @IsTest
    static void statusForCase_caseWithoutOrder_saysSo() {
        Case c = [SELECT Id FROM Case WHERE Subject = 'Plain case' LIMIT 1];
        Test.startTest();
        OrderService.OrderStatusResult r = OrderService.statusForCase(c.Id);
        Test.stopTest();

        Assert.isFalse(r.found);
        Assert.isTrue(r.message.contains('no linked order'));
        Assert.areEqual(0, apiCalls);
    }

    @IsTest
    static void statusForCase_nullId_throwsAuraException() {
        Boolean thrown = false;
        try {
            OrderService.statusForCase(null);
        } catch (AuraHandledException e) {
            thrown = true;
        }
        Assert.isTrue(thrown, 'A null case Id should throw AuraHandledException');
    }

    // =====================================================
    // CheckOrderAction
    // =====================================================

    @IsTest
    static void check_syncsLocalStatus() {
        Test.setMock(HttpCalloutMock.class, new OrderApiMock('OK'));
        Test.startTest();
        List<CheckOrderAction.Result> res = CheckOrderAction.checkOrders(
            new List<CheckOrderAction.Request>{ checkReq('ORD-1002') }
        );
        Test.stopTest();

        Assert.areEqual('Delayed', res[0].status);
        Assert.isTrue(res[0].hasProblem);
        Order_Request__c local = [SELECT Status__c FROM Order_Request__c WHERE Order_Number__c = 'ORD-1002'];
        Assert.areEqual('Delayed', local.Status__c, 'Local record should be synced with the live status');
    }

    @IsTest
    static void check_mixedBatch_keepsResultOrder() {
        Test.setMock(HttpCalloutMock.class, new OrderApiMock('OK'));
        Test.startTest();
        List<CheckOrderAction.Result> res = CheckOrderAction.checkOrders(
            new List<CheckOrderAction.Request>{ checkReq('ORD-1001'), checkReq(''), checkReq('ORD-9999') }
        );
        Test.stopTest();

        Assert.areEqual(3, res.size());
        Assert.areEqual('Shipped', res[0].status);
        Assert.isTrue(res[1].message.contains('Please provide'));
        Assert.isNull(res[2].status);
        Assert.isTrue(res[2].message.contains('could not find'));
    }

    @IsTest
    static void check_200SameOrder_makesOnlyOneCallout() {
        List<CheckOrderAction.Request> reqs = new List<CheckOrderAction.Request>();
        for (Integer i = 0; i < 200; i++) {
            reqs.add(checkReq('ORD-1002'));
        }
        Test.setMock(HttpCalloutMock.class, new OrderApiMock('OK'));
        Test.startTest();
        List<CheckOrderAction.Result> res = CheckOrderAction.checkOrders(reqs);
        Test.stopTest();

        Assert.areEqual(200, res.size());
        Assert.areEqual(1, apiCalls, 'Duplicate order numbers must share one callout');
        Assert.areEqual('Delayed', res[199].status);
    }

    @IsTest
    static void check_120DifferentOrders_stopsBeforeCalloutLimit() {
        List<CheckOrderAction.Request> reqs = new List<CheckOrderAction.Request>();
        for (Integer i = 0; i < 120; i++) {
            reqs.add(checkReq('ORD-' + (2000 + i)));
        }
        Test.setMock(HttpCalloutMock.class, new OrderApiMock('OK'));
        Test.startTest();
        List<CheckOrderAction.Result> res = CheckOrderAction.checkOrders(reqs);
        Test.stopTest();

        Integer answered = 0;
        Integer tooMany = 0;
        for (CheckOrderAction.Result r : res) {
            if (r.status == 'Delayed') {
                answered++;
            }
            if (r.message != null && r.message.contains('Too many')) {
                tooMany++;
            }
        }
        Assert.areEqual(120, res.size());
        Assert.areEqual(100, apiCalls, 'Callouts must stop at the 100 limit');
        Assert.areEqual(100, answered);
        Assert.areEqual(20, tooMany);
    }

    // =====================================================
    // CreateOrderCaseAction
    // =====================================================

    @IsTest
    static void createCase_forDelayedOrder_createsLinkedCase() {
        Test.startTest();
        List<CreateOrderCaseAction.Result> res = CreateOrderCaseAction.createCases(
            new List<CreateOrderCaseAction.Request>{ caseReq('ORD-1002', 'My order is very late.') }
        );
        Test.stopTest();

        Assert.isTrue(res[0].success);
        Assert.isNotNull(res[0].caseNumber);
        Case c = [
            SELECT Subject, Description, Order_Request__r.Order_Number__c
            FROM Case WHERE Order_Request__r.Order_Number__c = 'ORD-1002'
        ];
        Assert.areEqual('Order issue: ORD-1002', c.Subject);
        Assert.areEqual('My order is very late.', c.Description);
    }

    @IsTest
    static void createCase_calledTwice_doesNotDuplicate() {
        Test.startTest();
        List<CreateOrderCaseAction.Result> first = CreateOrderCaseAction.createCases(
            new List<CreateOrderCaseAction.Request>{ caseReq('ORD-1002', 'Late') }
        );
        List<CreateOrderCaseAction.Result> second = CreateOrderCaseAction.createCases(
            new List<CreateOrderCaseAction.Request>{ caseReq('ORD-1002', 'Late again') }
        );
        Test.stopTest();

        Assert.areEqual(first[0].caseNumber, second[0].caseNumber, 'Second call should reuse the open case');
        Assert.isTrue(second[0].message.contains('already open'));
        Assert.areEqual(1, [SELECT COUNT() FROM Case WHERE Order_Request__r.Order_Number__c = 'ORD-1002']);
    }

    @IsTest
    static void createCase_sameOrderTwiceInOneBatch_createsOneCase() {
        Test.startTest();
        List<CreateOrderCaseAction.Result> res = CreateOrderCaseAction.createCases(
            new List<CreateOrderCaseAction.Request>{ caseReq('ORD-1002', 'A'), caseReq('ORD-1002', 'B') }
        );
        Test.stopTest();

        Assert.areEqual(res[0].caseNumber, res[1].caseNumber);
        Assert.areEqual(1, [SELECT COUNT() FROM Case WHERE Order_Request__r.Order_Number__c = 'ORD-1002']);
    }

    @IsTest
    static void createCase_unknownOrBlankOrder_createsNothing() {
        Integer before = [SELECT COUNT() FROM Case];
        Test.startTest();
        List<CreateOrderCaseAction.Result> res = CreateOrderCaseAction.createCases(
            new List<CreateOrderCaseAction.Request>{ caseReq('ORD-9999', 'x'), caseReq('', 'y') }
        );
        Test.stopTest();

        Assert.isFalse(res[0].success);
        Assert.isTrue(res[0].message.contains('could not find'));
        Assert.isFalse(res[1].success);
        Assert.areEqual(before, [SELECT COUNT() FROM Case], 'No case should be created');
    }

    @IsTest
    static void createCase_200Orders_isBulkSafe() {
        List<CreateOrderCaseAction.Request> reqs = new List<CreateOrderCaseAction.Request>();
        for (Integer i = 0; i < 200; i++) {
            reqs.add(caseReq('ORD-' + (2000 + i), 'Bulk issue ' + i));
        }
        Test.startTest();
        List<CreateOrderCaseAction.Result> res = CreateOrderCaseAction.createCases(reqs);
        Integer dmlUsed = Limits.getDmlStatements();
        Integer queriesUsed = Limits.getQueries();
        Test.stopTest();

        Assert.areEqual(200, res.size());
        for (CreateOrderCaseAction.Result r : res) {
            Assert.isTrue(r.success, 'Every request should succeed: ' + r.message);
        }
        Assert.areEqual(200, [SELECT COUNT() FROM Case WHERE Subject LIKE 'Order issue: ORD-2%']);
        // Bulk safe means a handful of statements, not hundreds.
        Assert.isTrue(dmlUsed <= 5, 'DML statements used: ' + dmlUsed);
        Assert.isTrue(queriesUsed <= 10, 'Queries used: ' + queriesUsed);
    }

    // =====================================================
    // Security: least-privilege users
    // =====================================================

    @IsTest
    static void permissionSetUser_canCheckOrderAndCreateCase() {
        User u = [SELECT Id FROM User WHERE Username = :userName('with') LIMIT 1];
        Test.setMock(HttpCalloutMock.class, new OrderApiMock('OK'));
        Test.startTest();
        System.runAs(u) {
            List<CheckOrderAction.Result> check = CheckOrderAction.checkOrders(
                new List<CheckOrderAction.Request>{ checkReq('ORD-1002') }
            );
            Assert.areEqual('Delayed', check[0].status);

            List<CreateOrderCaseAction.Result> created = CreateOrderCaseAction.createCases(
                new List<CreateOrderCaseAction.Request>{ caseReq('ORD-1002', 'Late order') }
            );
            Assert.isTrue(created[0].success, 'Message was: ' + created[0].message);
        }
        Test.stopTest();
    }

    @IsTest
    static void userWithoutPermissionSet_isBlocked() {
        User u = [SELECT Id FROM User WHERE Username = :userName('without') LIMIT 1];
        Test.setMock(HttpCalloutMock.class, new OrderApiMock('OK'));
        Boolean blocked = false;
        Test.startTest();
        System.runAs(u) {
            try {
                CheckOrderAction.checkOrders(new List<CheckOrderAction.Request>{ checkReq('ORD-1002') });
            } catch (QueryException e) {
                blocked = true;
            }
        }
        Test.stopTest();
        Assert.isTrue(blocked, 'A user without Order_Assistant must not read Order_Request__c');
    }
}