HttpRequest req = new HttpRequest();
req.setEndpoint('callout:Order_API/ORD-1003.json');
req.setMethod('GET');
HttpResponse res = new Http().send(req);
System.debug('STATUS: ' + res.getStatusCode());
System.debug('TYPE: ' + res.getHeader('Content-Type'));
System.debug('BODY: ' + res.getBody());