@IsTest
private class OrderCaseFlowTest {

    private static Id queueId() {
        return [SELECT Id FROM Group WHERE Type = 'Queue' AND DeveloperName = 'Order_Support' LIMIT 1].Id;
    }

    @IsTest
    static void caseWithOrder_goesToQueueWithHighPriority() {
        Order_Request__c o = new Order_Request__c(Order_Number__c = 'ORD-5001', Status__c = 'Delayed');
        insert o;

        Test.startTest();
        Case c = new Case(Subject = 'Flow test', Origin = 'Web', Status = 'New',
            Priority = 'Low', Order_Request__c = o.Id);
        insert c;
        Test.stopTest();

        Case saved = [SELECT Priority, OwnerId FROM Case WHERE Id = :c.Id];
        Assert.areEqual('High', saved.Priority, 'Priority should be raised to High');
        Assert.areEqual(queueId(), saved.OwnerId, 'Case should be owned by the Order Support queue');
    }

    @IsTest
    static void caseWithoutOrder_isLeftAlone() {
        Test.startTest();
        Case c = new Case(Subject = 'Plain case', Origin = 'Web', Status = 'New', Priority = 'Low');
        insert c;
        Test.stopTest();

        Case saved = [SELECT Priority, OwnerId FROM Case WHERE Id = :c.Id];
        Assert.areEqual('Low', saved.Priority, 'Priority must not change');
        Assert.areEqual(UserInfo.getUserId(), saved.OwnerId, 'Owner must not change');
    }

    @IsTest
    static void bulk200Cases_areAllRouted() {
        Order_Request__c o = new Order_Request__c(Order_Number__c = 'ORD-5002', Status__c = 'Delayed');
        insert o;
        List<Case> cases = new List<Case>();
        for (Integer i = 0; i < 200; i++) {
            cases.add(new Case(Subject = 'Bulk flow ' + i, Origin = 'Web', Status = 'New',
                    Priority = 'Low', Order_Request__c = o.Id));
        }

        Test.startTest();
        insert cases;
        Test.stopTest();

        Assert.areEqual(200, [
                SELECT COUNT() FROM Case
                WHERE Subject LIKE 'Bulk flow %' AND Priority = 'High' AND OwnerId = :queueId()
            ], 'All 200 cases should be routed');
    }
}