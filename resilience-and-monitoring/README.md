## 1. What are the weakneses of the current Gitlab architecture from resilience perspective?

Current architecture with only one instance of GitLab is a single point of failure. Considering GitLab is a collection of opensource components (Redis, Gitaly, etc.) any failure on the host (low disk space, CPU, EBS attached volumes) will impact the whole service.  Also, backups and upgrades require downtime.  High availability or availability zone redundancy is not implemented, so any failure in the region will impact the service.

## 2. What target architecture do you suggest to improve resiliency

I would create two GitLab EC2 instances in two availability zones, with a load balancer in front of them.  The instances will be configured to use the same RDS database (already multi-AZ) and S3 bucket (artifacts and packages) for storage. The instances can be in an autoscaling group for additional zone availability. 
Also, I would configure GitLab in high availability, using Redis (multi AZ replication) and Gitaly (dedicated nodes behind praefect, the gitlab's reverse proxy). Backups can be taken from the RDS database and S3 bucket without downtime.  Upgrades can be performed on one instance at a time, with the load balancer directing traffic to the healthy instance.
At the same time, I would implement the CI runners outside the server, either in another autoscaling EC2 group or, ideally, in a EKS cluster which will manage concurrent compilations and autoscaling more effectively (karpenter, etc.).

## 3. What monitoring practices would you implement on Gitlab to prevent service outages and degradation and be alerted as soon as possible when problem occurs?

There are several monitoring solutions that can be used, ideally, all of them.
- From the AWS perspective, CloudWatch can help to alert about common metrics like EBS space or latency, RDS CPU, memory or connections, etc.
- Use the Gitlab app metrics to export to the company preferred log collector (DataDog, Prometheus, etc.). If AWS managed services are preferred, an Amazon Managed Prometheus/Grafana service would be my preference, as it can be used for other metrics.
- External checks to verify application liveness and response time, using small CI jobs, git clone/push tests or artifact availability.

As state-of-the-art monitoring is mentioned in this scenario, I would use keephq AI assisted alert manager to retrieve information from Prometheus and other alerting sources to intelligent filter, correlate and de-duplicate alerts, reduce noise, enrich alerts and smart scale.

## 4. How would you automate the runbook of Gitlab (upgrades, configuration, etc.)

- IaC for infrastructure: Terraform or OpenTofu for RDS, S3, EC2, ALB, etc.
- For configuration, gitlab.rb is the main configuration file (contains the configuration of all the open source components) and should be managed in a git repository, with a CI/CD pipeline to deploy changes to the instances, however, if stored in a GitLab repo, an eventual misconfiguration could bring gitlab down, loosing the access to the file and configuration restore/update. So I would define a DR procedure, for instance the Gitlab pipeline should have enough static tests to prevent misconfigurations, deploy only to one instance and be able to revert the changes on failures, etc. but still, Also, I would backup the configuration in for instance, version controlled S3, creating a DR procedure that can be manually triggered (automated with an ansible recipe). 
- For upgrades, ideally they should be automated in a pipeline but we have the same circular dependency problem.  I would suggest to have another GitLab for operations, which will break this and other dependencies, however as this scenario started with a pretty simple gitlab installation, an intermediate solution can be also be considered. In my personal case, my preference in this case would be to use Ansible for certain configuration management tasks, so I would automate the upgrade through ansible, one EC2 instance at a time with a pre-ugrade snapshot and post-checks, keeping a rollback path. Playbooks (recipes) are going to be pretty small and repeatable, because the Omnibus installation of GitLab itself uses a Chef recipe for version upgrades that it is very reliable and tested. 
- Backup of RDS and GitLab can be done to S3 with automated restore tests in a non-production environment. GitLab Native Backup is generally preferred but Amazon Backup can be chosen in order to stay aligned with other backups.
