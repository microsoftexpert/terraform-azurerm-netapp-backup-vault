# ---------------------------------------------------------------------------------------------------------------------
# Identity
# ---------------------------------------------------------------------------------------------------------------------

output "id" {
  description = "The Azure Resource ID of the backup vault. This is what a volume's data_protection_backup_policy block consumes as backup_vault_id - volumes reference the vault by ID, not by name."
  value       = azurerm_netapp_backup_vault.this.id
}

output "name" {
  description = "The backup vault name."
  value       = azurerm_netapp_backup_vault.this.name
}

output "account_name" {
  description = "The NetApp account this backup vault belongs to."
  value       = azurerm_netapp_backup_vault.this.account_name
}

output "resource_group_name" {
  description = "The resource group holding the NetApp account."
  value       = azurerm_netapp_backup_vault.this.resource_group_name
}

output "location" {
  description = "The region the backup vault resides in, normalized by the provider (an input of \"East US\" is emitted as \"eastus\"). Emitted because a volume and its vault should share a region, and nothing in Terraform enforces that."
  value       = azurerm_netapp_backup_vault.this.location
}

output "account_id" {
  description = "The Azure Resource ID of the parent NetApp account, derived by trimming the vault segment from this vault's ID. This is the scope a backup policy and a snapshot policy also live at, and the scope at which the RBAC to manage backups is most naturally granted. Derived from the ID because the subscription ID is provider configuration and never a module input."
  value       = trimsuffix(azurerm_netapp_backup_vault.this.id, "/backupVaults/${azurerm_netapp_backup_vault.this.name}")
}

output "arm_resource_type" {
  description = "The ARM resource type this module creates. Useful when authoring an Azure Policy definition or a diagnostic rule that must name the type rather than an instance."
  value       = "Microsoft.NetApp/netAppAccounts/backupVaults"
}

output "tags" {
  description = "The tags applied to the vault. Echoed because tags are this resource's only descriptive surface and its only in-place updatable argument, so a composition auditing tag coverage can read them back from here."
  value       = azurerm_netapp_backup_vault.this.tags
}

output "tag_count" {
  description = "The number of tag pairs on the vault, against an Azure ceiling of 50 per resource. Emitted so a composition that merges an organization-wide tag set into a module-level set can see how close the result is to the limit before an apply rejects it."
  value       = length(azurerm_netapp_backup_vault.this.tags)
}

# ---------------------------------------------------------------------------------------------------------------------
# DESTROY SEMANTICS - read these before wiring this module into anything that gets torn down
#
# The two outputs below describe OPPOSITE failure modes of the same operation, selected by a provider feature the
# caller sets and this module cannot see. Both are emitted because the wrong assumption in either direction is
# expensive: one direction blocks an environment teardown, the other silently destroys the backups.
# ---------------------------------------------------------------------------------------------------------------------

output "destroy_fails_while_backups_remain" {
  description = "Always true under the provider's DEFAULT configuration. Destroying a vault that still holds backups does NOT detach, orphan or silently drop them - the delete FAILS, with an error naming the missing delete-backups-on-backup-vault-destroy provider feature. Microsoft states the same requirement independently: all backups under a vault must be deleted before the vault can be deleted. Plan an environment teardown accordingly - the vault will not come down on its own, and retrying will not help until either the backups are removed or the caller opts in to the feature below."
  value       = true
}

output "provider_feature_that_forces_destroy" {
  description = "The name of the provider feature a caller must set to true, inside provider azurerm { features { netapp { ... } } }, for a destroy of this vault to delete the backups it holds rather than fail. It defaults to FALSE. This is caller-side provider configuration and can never be a module variable, so the module can neither set it nor detect it - it is named here so the destroy behaviour is decided deliberately rather than discovered during a teardown."
  value       = "delete_backups_on_backup_vault_destroy"
}

output "destroy_deletes_every_backup_when_that_feature_is_enabled" {
  description = "Always true, and it is irreversible. With the delete-backups feature enabled, destroying this vault enumerates every backup it holds and deletes each one before removing the vault. There is no confirmation, no retention window and no partial scope - the whole vault is drained. A backup vault is often the only copy of data that outlived its volume, so enabling that feature converts a routine destroy into permanent data loss."
  value       = true
}

output "destroy_vault_retry_attempts" {
  description = "How many times the provider retries the whole vault delete when a backup appears in the vault mid-teardown - a real race, because a backup started just before its volume was deleted can take time to show up. After this many attempts the destroy fails outright."
  value       = 5
}

output "destroy_backup_delete_retry_attempts" {
  description = "How many times the provider retries deleting each individual backup, at 30-second intervals, while Azure reports that a backup transfer is still in progress. Multiplied out this is why the delete timeout defaults to two hours rather than the usual thirty minutes - a vault holding many in-flight backups can legitimately take a very long time to drain."
  value       = 120
}

output "only_tags_are_updatable" {
  description = "Always true. The provider's update path acts on exactly one argument - tags. name, resource_group_name, account_name and location are all force-new, so changing any of them destroys and recreates the vault. Because a replacement is not a migration, that is the same data-loss decision as a destroy, reached by an edit that reads like a rename."
  value       = true
}

output "timeout_defaults" {
  description = "The provider's built-in timeouts for this resource, which appear nowhere in the schema. Note how asymmetric they are: the destroy path is four times the create path and twenty-four times the read, because destroying a vault means draining it first. Any module or document claiming a flat 30m default for this resource is wrong in the direction that truncates a teardown."
  value = {
    create = "90m"
    read   = "5m"
    update = "120m"
    delete = "120m"
  }
}

output "effective_timeouts" {
  description = "The timeouts actually in force: the caller's values where supplied, the provider's defaults otherwise. Worth reading back, because object-type conversion silently discards any attribute name that was misspelled - a mistyped `delete` key leaves the two-hour default in place with no warning, which is the safe direction, whereas a mistyped override intended to RAISE it leaves the caller believing they have more headroom than they do."
  value = {
    create = try(coalesce(var.timeouts.create, "90m"), "90m")
    read   = try(coalesce(var.timeouts.read, "5m"), "5m")
    update = try(coalesce(var.timeouts.update, "120m"), "120m")
    delete = try(coalesce(var.timeouts.delete, "120m"), "120m")
  }
}

# ---------------------------------------------------------------------------------------------------------------------
# Platform facts the provider schema cannot express
#
# This resource has four arguments and no configuration surface. Almost everything a control owner needs to know about
# a backup vault is a service behaviour rather than a setting, so it is stated here rather than left to be discovered.
# ---------------------------------------------------------------------------------------------------------------------

output "is_prerequisite_for_any_backup" {
  description = "Always true. A backup vault must exist before any Azure NetApp Files backup can be created, policy-based or manual. This module is therefore upstream of every backup in the account - nothing here produces a backup by itself, and the absence of one is not an error this module can raise."
  value       = true
}

output "backups_survive_deletion_of_their_volume" {
  description = "Always true, and it is the opposite of the intuition most teardown scripts encode. Deleting an Azure NetApp Files volume RETAINS its backups under the vault. That is the point of a vault, but it also means a composition that destroys its volumes and expects the vault to empty itself will find the vault still full - and, per the destroy outputs above, refusing to be deleted."
  value       = true
}

output "restore_is_same_region_only" {
  description = "Always true. Backups in this vault can be restored only to new Azure NetApp Files volumes within the same region. A backup vault is a long-term retention and compliance mechanism, NOT a cross-region disaster-recovery mechanism - if regional failure is in scope, cross-region volume replication is the control that addresses it, and this vault is not a substitute for it."
  value       = true
}

output "backup_data_placement_is_service_managed" {
  description = "Always true, and it explains why this resource has no configuration. The location and storage tier of the backup DATA are chosen and managed by Azure NetApp Files and cannot be selected or changed by the customer. There is no redundancy setting, no tier setting and no immutability lock to configure here - do not read their absence as a hardening gap in the module."
  value       = true
}

output "backup_data_encryption_at_rest" {
  description = "How the backup data is encrypted at rest, for a control questionnaire. Azure NetApp Files applies AES-256 encryption when encoding received backup data and relies on the underlying Azure Storage account's built-in encryption at rest to store it. There is no customer-managed-key wiring on this resource - account-level encryption is configured on terraform-azurerm-netapp-account-encryption, which governs the volumes rather than the vaulted backups."
  value       = "AES-256, on service-managed Azure Storage"
}

output "backup_data_encryption_in_transit" {
  description = "How backup data reaches the vault, for a control questionnaire. Encrypted backup data is transmitted to Azure storage over HTTPS using TLS 1.2. Nothing about this is configurable on the resource."
  value       = "HTTPS, TLS 1.2"
}

output "one_vault_per_account_is_recommended" {
  description = "Always true. Multiple backup vaults per NetApp account are permitted, but Microsoft recommends exactly one. Instantiating this module per volume or per environment inside a single account is legal and is the pattern most likely to be regretted - each additional vault is one more object that must be fully drained before the account can be torn down."
  value       = true
}

output "max_manual_backups_per_volume_per_day" {
  description = "The Azure ceiling on on-demand backups of a single volume within a day, which is NOT adjustable by support request. Relevant to any pipeline that triggers a backup per deployment: the sixth one in a day is rejected by the service, and neither this module nor the plan can see the running count."
  value       = 5
}

output "max_combined_backup_retention_count" {
  description = "The Azure ceiling on backups retained per volume, counting the hourly, daily, weekly and monthly retention settings of a backup policy TOGETHER. A policy whose individual counts each look reasonable can still exceed this in aggregate. Retention is configured on terraform-azurerm-netapp-backup-policy, not here, but the ceiling applies to what lands in this vault."
  value       = 1019
}

output "max_protected_volume_size_tib" {
  description = "The largest volume, in TiB, that Azure NetApp Files backup can protect. This is a hard limit, not adjustable by support request - a volume above it cannot be backed up to this vault at all, which is a design constraint on large-volume workloads rather than a runtime error to handle."
  value       = 100
}

output "max_backup_enabled_volumes_per_subscription" {
  description = "The Azure ceiling on how many volumes in a subscription can have backup enabled, which is NOT adjustable by support request. Emitted because it is a subscription-wide limit that no single composition can see, and it is reached by adding volumes rather than by anything done to this vault."
  value       = 2000
}
