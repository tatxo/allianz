# Encryption Management — KMS Key Rotation (BYOK)

## 1. What are the main challenges of applying key rotation, and what impacts can you identify?

Main challenges I can see for this key rotation is the usage of a external HSM, that gives some constraints regarding the key rotation automation in AWS:
- Imported keys in AWS cannot use post-quantum algorithms as per today.
- Data encrypted with the old key has to be unencrypted and encrypted with the new key, in order to be able to deprecate the old key. 
- The keys are stored in a different account so IAM permissions and cross-account policies must be aligned and tested.
- Assuming there is many keys, the rotation should be automated to minimize human error. 
- Data migration can eventually generate downtimes.
So I can see this process will impact the HSM processes, all the AWS accounts, all the services using the keys for encryption and monitoring and alerting processes. Also if the company follows PCI or other security or data management standards, the process has to be fully compliant.

AWS KMS can rotate keys automatically only when AWS creates the key material. Because our keys use imported external material, we have to handle rotation ourselves: 
  - Generate new keys in the HSM, export and wrap with KSM public key.
  - Validate transport and encryption parameters (VPN, post-quantum safe?) 
  - Import it into KMS 
  - Trigger the rotation from AWS. 
This needs a repeatable schedule, approvals, ideally automation, and audit evidence. As old data is not re-encrypted automatically, I am assuming we want to re-encrypt the old-key encrypted data with the new key, so we will need to:
  - Perform a RDS snapshot, copy and restore.
  - Migrate DynamoDB data.
  - Rewrite existing S3 objects.
So main challenges are to build a repeatable automation and audit with a fully tested process, avoiding data loss or unability to access encrypted data. To prevent downtimes or extra costs is also a challenge.
Cross-account policies, grants, aliases, and application access must remain aligned, because we are using a security account to store them, but services in other accounts using them.
Finally, rotation in place keeps the same key ARN, making it hard to tell from a resource's configuration whether its existing data was re-encrypted, so we need to track / label the rotation generation and re-encryption status of each resource and ideally create an alert if a resource is non-compliant.

## 2. What are the steps to apply key rotation (high level)?

- We generate a key pair in KSM and we import the public key in KSM, that is the key we will use to encrypt the HSM generated key to transport it to AWS (use VPN or secure channel).
- We import the HSM generated key into KSM, defining an alias as required.
- I would suggest to do an inventory of all services affected in AWS and automate the process to be tested in not relevant equivalent infra, or ephemeral resources. Also a test of backup and recovery in HSM is suggested. If outages appear has to be docummented, minimized in order to define a proer maintenance window.
- Trigger rotation in KMS and verify encryption and decryption of new data. Tag resources in this state.
- Migrate old data in dynamoDB, S3 objects and RDS (decrypt old data with old key and re-encrypt it with the new key).  Test all data can be decrypted with the new key and cross account access from DEV and PROD is aligned. Tag resources in this state.
- Automate the verification of all impacted AWS resources in order to alert from resources not compliant or still using the old key.
- Disable old key but not delete it for now.

## 3. How can we identify non-compliant RDS, DynamoDB, and S3 resources with AWS managed services?

If we are automating the process, we can use tags to identify the not-aligned resources, however, there are other complementary methods we could use:
 - Enable AWS Config in each account and region, and add this collected data in the Security account so we have the data centralized. Config rules can check if RDS and DynamoDB data is encrypted, and S3 buckets have default encryption enabled, however in order to verify that old the data is encrypted with the new key, we need an additional check via, for instance, Lambda that could verify this encryption match.
 - Check the key's rotation date. 
 - Although centralized logs like DataDog or Prometheus are common, which allows us to define rules and alerts for all accounts with few pieces, if we want to use AWS managed services we can send this config changes to AWS Security Hub, and Amazon Evenbrite could also send a notification when a resource is not-compliant. CloudTrail logs could also be used although an additional tool for analysis or filtering is suggested (Lambda, etc.) I would suggest further evaluation for this multipiece setup.

## 4. What is the best way to protect key material during transport from the HSM to AWS KMS?

This question is somehow answered in my previous comments. Principal and most important part is never export from HSM in plaintext, even though temporarily, as it can be captured by tools like Dropbox, time-machine, etc.
To transport I would suggest an encrypted channel (TLS), preferably through a private dedicated link.  If transportation is a concern for any reason, a post-quantum safe algorithm is suggested to encrypt the key before leaving HSM.

The public key and token to encrypt the key in HSM can be temporary, (expiring in 24 hours) so we ensure not any left-over is valid after that time.

For additional security or for regulation compliance, segregation of duties could be suggested, limiting import and rotation permissions to a dedicated role in AWS, and segregating HSM operation from approval and import.  

Additional security measures include to log all operations in HSM and CloudTrail, as they can be also very useful for audit or troubleshooting purposes.
