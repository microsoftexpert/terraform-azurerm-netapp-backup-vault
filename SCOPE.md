# SCOPE — terraform-azurerm-netapp-backup-vault

## Design intent
Manages one Azure NetApp Files **backup vault** — the destination that volume backups are written to. The single resource `azurerm_netapp_backup_vault` is named `this`. This is deliberately a separate module from the backup *policy*: a vault is a storage destination with its own lifecycle, one vault serves many volumes and many policies, and the two are supplied to a volume as an independent pair of Resource IDs. The module is small because the resource is — beyond its addressing it has no configuration surface at all, which is itself worth documenting so nobody goes looking for a redundancy or immutability setting that does not exist here.

## In scope
- `azurerm_netapp_backup_vault` — a single resource named `this`, with its optional `timeouts` block.

## Out of scope / consumed by name
- The NetApp account (`account_name`) — owned by `terraform-azurerm-netapp-account`, consumed **by name**, not by Resource ID.
- The resource group — consumed via `resource_group_name`; this module does not create it.
- **Retention.** How many backups are kept is decided by `terraform-azurerm-netapp-backup-policy`, not here. A vault with no policy pointed at it holds nothing.
- **Which volumes back up here.** A volume opts in through its own `data_protection_backup_policy` block, naming this vault's `id` alongside a policy `id`. The vault does not know its members.
- Diagnostic settings and RBAC — composed from `terraform-azurerm-monitor-diagnostic-setting` and `terraform-azurerm-role-assignments` against this module's `id`.

## Consumes
| Input | Type | Source module |
|---|---|---|
| `resource_group_name` | `string` | `terraform-azurerm-resource-group` (`name`) |
| `account_name` | `string` | `terraform-azurerm-netapp-account` (`name`) |
| `location` | `string` | caller / `terraform-azurerm-netapp-account` (`location`) |

## 🔑 Required Azure RBAC Roles / Permissions
- `Contributor` on the resource group holding the NetApp account, or a custom role covering `Microsoft.NetApp/netAppAccounts/backupVaults/*`.
- Read access on the NetApp account, so the vault can be created within it.
- No data-plane or Key Vault permission is needed here.

> Note the operational consequence: **a caller who enables `features { netapp { delete_backups_on_backup_vault_destroy = true } }` turns destroying this vault into irreversible deletion of every backup in it**, so write access here plus that provider flag is destroy access over the recovery copies. Without the flag the destroy simply fails. Scope the role accordingly.

## Azure Prerequisites
- An existing NetApp account, in the **same region** as this vault and as the volumes whose backups land here.
- The caller configures the `provider "azurerm" { features {} }` block, auth, and subscription; the module declares none of these.

## Emits
| Output | Description | Kind |
|---|---|---|
| `id` | The Azure Resource ID of the backup vault | Passthrough |
| `name` | The backup vault name | Passthrough |
| `account_name` | The NetApp account this backup vault belongs to | Passthrough |
| `resource_group_name` | The resource group holding the NetApp account | Passthrough |
| `location` | The region the backup vault resides in, normalized by the provider (an input of "East US" is emitted as "eastus") | Passthrough |
| `account_id` | The Azure Resource ID of the parent NetApp account, derived by trimming the vault segment from this vault's ID | Passthrough |
| `arm_resource_type` | The ARM resource type this module creates | Derived |
| `tags` | The tags applied to the vault | Passthrough |
| `tag_count` | The number of tag pairs on the vault, against an Azure ceiling of 50 per resource | Passthrough |
| `destroy_fails_while_backups_remain` | Always true under the provider's DEFAULT configuration | Constant |
| `provider_feature_that_forces_destroy` | The name of the provider feature a caller must set to true, inside provider azurerm { features { netapp {  | Derived |
| `destroy_deletes_every_backup_when_that_feature_is_enabled` | Always true, and it is irreversible | Constant |
| `destroy_vault_retry_attempts` | How many times the provider retries the whole vault delete when a backup appears in the vault mid-teardown - a real race, because a backup started just before its volume was deleted can take time to show up | Passthrough |
| `destroy_backup_delete_retry_attempts` | How many times the provider retries deleting each individual backup, at 30-second intervals, while Azure reports that a backup transfer is still in progress | Passthrough |
| `only_tags_are_updatable` | Always true | Constant |
| `timeout_defaults` | The provider's built-in timeouts for this resource, which appear nowhere in the schema | Derived |
| `effective_timeouts` | The timeouts actually in force: the caller's values where supplied, the provider's defaults otherwise | Derived |
| `is_prerequisite_for_any_backup` | Always true | Constant |
| `backups_survive_deletion_of_their_volume` | Always true, and it is the opposite of the intuition most teardown scripts encode | Constant |
| `restore_is_same_region_only` | Always true | Constant |
| `backup_data_placement_is_service_managed` | Always true, and it explains why this resource has no configuration | Constant |
| `backup_data_encryption_at_rest` | How the backup data is encrypted at rest, for a control questionnaire | Derived |
| `backup_data_encryption_in_transit` | How backup data reaches the vault, for a control questionnaire | Derived |
| `one_vault_per_account_is_recommended` | Always true | Constant |
| `max_manual_backups_per_volume_per_day` | The Azure ceiling on on-demand backups of a single volume within a day, which is NOT adjustable by support request | Passthrough |
| `max_combined_backup_retention_count` | The Azure ceiling on backups retained per volume, counting the hourly, daily, weekly and monthly retention settings of a backup policy TOGETHER | Passthrough |
| `max_protected_volume_size_tib` | The largest volume, in TiB, that Azure NetApp Files backup can protect | Passthrough |
| `max_backup_enabled_volumes_per_subscription` | The Azure ceiling on how many volumes in a subscription can have backup enabled, which is NOT adjustable by support request | Passthrough |

> No secret is emitted; this resource carries none.

## Provider gotchas
- Force-new: `name`, `resource_group_name`, `account_name`, and `location` — every field except `tags`.
- **A replacement is not a migration.** Renaming or moving the vault creates a new one; existing backups do not follow, and the old vault's contents go with it.
- **Destroying the vault fails while it still holds backups.** The provider refuses with *"cannot delete backups from backup vault due to missing DeleteBackupsOnBackupVaultDestroy feature set as true"*. The caller can opt in with `features { netapp { delete_backups_on_backup_vault_destroy = true } }`, which then deletes every backup irreversibly. There is no soft-delete or retention lock either way. **This is a caller-side `features {}` setting, so it is not — and cannot be — a module variable.**
- The resource has **no redundancy, retention, or immutability configuration**. Retention belongs to the backup policy; everything else is service-managed. A hardening option you are looking for is probably not here.
- A vault and the volumes backing up to it should be in the same region, but the relationship is expressed only inside each volume's configuration — nothing validates it.
- The provider will not initialize without a caller-side `features {}` block; that belongs to the root module, not here.

## Design decisions
- Per this module suite's single-primary-resource convention, the resource is named `this`.
- **The vault and the policy are separate modules rather than one combined module**, following this suite's ownership rule: they have independent lifecycles, and the cardinality is genuinely many-to-many — one vault serves many policies and many volumes. Combining them would force a caller to create a redundant vault for each retention scheme.
- The module adds **no `validation {}` blocks**, because there is no closed value set and no cross-field rule to enforce; every input is a free-form addressing string. Where a resource has nothing checkable, this suite says so rather than inventing a check.
- `location` is emitted deliberately, even though it is an input echoed back: a volume and its vault should share a region and nothing enforces it, so a composition needs to be able to compare them.
- Per this suite's convention of documenting a resource's absent surface as well as its present one, the *Provider gotchas* section states plainly that there is no redundancy or immutability setting here — the absence is the useful fact.
- The permissions section notes that write access **combined with the caller-side `delete_backups_on_backup_vault_destroy` provider flag** implies destroy access over the backups. Without that flag the destroy fails rather than cascading. Both are operational consequences rather than configuration ones.
- These are this module suite's conventions; all argument facts are confirmed against the live provider schema.
