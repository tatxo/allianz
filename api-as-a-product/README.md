# API as a Product — Public and Private API Architecture

## 1. What weaknesses can you see on the current architecture?

Definitely the most evident weakness, and I would say, misconfiguration, is to use the same public endpoint for both internal and external APIs. Although a common configuration specially in the cloud due to most services working out of the box with public endpoints, it is definitely a very bad practice.

This carries a lot of additional challenges, like to apply the same security measures and operational costs to internal APIs than to the external, can create eventual bottlenecks, or simply a network outage or a misconfiguration will affect all APIs. Endpoints should be exposed at the minimum required, as they are constatly objective of attacks and bot misusage.

Also latency of the internal application is affected, because queries to internal APIs have to travel to the internet and back to the systems, passing through more points of failures. This method is generally not compliant with most security standards (PCI, ISO, etc.)

The fact of the regional API Gateway to be directly reachable bypassing the firewalls and/or shields is also critical. WAF should not be attached only to CloudFront. 

A single entry point (domain) also creates some challenges because certain services like Cloudfront or Cloudflare have rate-limits that could eventually generate an outage of all APIs.

Also note that this setup has not any redundancy or failover defined, so an availability problem in one region creates a major service outage.

At the same time, the CloudFront -> global WAF -> regional WAF -> Lambda authorizer -> backend sounds to me like it can generate unafordable latency issues.

## 2. What would the new architecture be?

I would start segregating the APIs between three main consumers:
- private APIs accesed only internally (VPC, Transit gateway, etc.)
- partner APIs (for instance some banks require private links for communication)
- public APIs exposed to the internet with addecuate firealling, rate limits, shiedls, etc.

I would segregate the endpoints into differenciate domains, for instance:
- api.allianz-trade.com for public APIs
- api.allianz.io for internal APIs
- b2b-api.allianz-trade.com for partner APIs

For the public exposed APIs, I would use the current CloudFront + global WAF + Shield Advanced + Lambda, public Route 53 zone, however a further analysis is recommended to increase edge security, like rate limits, bot control, IP reputation, etc. Also the Lambdas have to enable origin control rules to avoid direct access. 
For the internal APIs, we could use a private REST API Gateway or an internal ALB (simpler), private Route 53 zone, no CloudFront, public DNS or public API Gateway, however I won't consider internal connections trusted, certificates, authorization and authentication is still suggested in trusted connections. 
Partners APIs yet to be analized, but an option could be to use a private REST API Gateway with a VPC endpoint.

As many changes are required, including some service decommision, I would suggest to do a step migration, starting with the internal APIs, then the public APIs and finally the partner APIs, taking the migration as an opportunity to enable high availability and multi-region failovers, which eventually could help to reduce downtimes.

## 3. How could CloudFront route traffic to multiple API Gateways by path?

CloudFront supports multiple origins and multiple cache behaviours, including a path pattern (for instance `/payments/*`), and a target origin (for instance an API gateway URL). At the same, allowed HTTP methods, WAF rules, logging configurations, etc can be defined. However, CloudFront does not support dynamic origin selection per request. It selects the origin based on the cache behaviour that matches the request path. So in a real case, to route to multiple API Gateways, you have to create multiple origins and multiple cache behaviours, one for each API Gateway.

Examples:
   - `https://abc123.execute-api.eu-west-1.amazonaws.com/payments`
   - `https://def456.execute-api.eu-west-1.amazonaws.com/auth`
   - `https://ghi789.execute-api.eu-west-1.amazonaws.com/v1`

I would need additional documentation to setup this properly in CloudFront, as I never had the opportunity to work in a similar project.

## 4. How to protect regional public API Gateway endpoints from traffic that bypasses CloudFront/WAF?

A regional API Gateway is reachable directly through its hostname, the only way of preventing this is disabling the public endpoing, and use private REST API Gateway to which we will give acess only to CloudFront using origin rules, denying everything else.
