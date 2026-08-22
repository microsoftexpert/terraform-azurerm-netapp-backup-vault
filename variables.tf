# ---------------------------------------------------------------------------------------------------------------------
# Primary identity - every addressing field is force-new
#
# A backup vault is the destination that NetApp Files volume backups are written to. It is deliberately a separate
# resource from the backup POLICY (which decides how many backups to keep): a vault is a storage destination with its
# own lifecycle, and one vault serves many volumes and many policies.
#
# `tags` is the ONLY updatable argument on this resource. Everything else replaces the vault, and replacing a vault is
# not a migration - backups do not move.
# ---------------------------------------------------------------------------------------------------------------------

variable "name" {
  description = <<-EOT
    The name of the backup vault within the NetApp account.

    A volume references its vault by **Resource ID**, so this name is not itself the join key - but renaming the vault
    replaces it, and a replacement is not a migration: backups do not move to the new vault.

    **Naming rule (enforced by the provider, mirrored here):** 1 to 64 characters; the first character must be a
    **letter**; the remainder may be letters, digits, underscores or hyphens. A leading digit is rejected. This is a
    stricter rule than the NetApp account's, which permits a leading hyphen or underscore, so a naming convention that
    works for the account will not necessarily work here.

    Immutable: changing this forces a new backup vault to be created.
  EOT
  type        = string

  validation {
    condition     = length(var.name) >= 1 && length(var.name) <= 64
    error_message = "name must be between 1 and 64 characters in length."
  }

  validation {
    condition     = can(regex("^[A-Za-z][-_0-9A-Za-z]*$", var.name))
    error_message = "name must start with a LETTER - a leading digit or hyphen is rejected - and may then contain only letters, digits, underscores or hyphens. Periods, spaces and slashes are rejected."
  }

  validation {
    condition     = !startswith(lower(trimspace(var.name)), "/subscriptions/")
    error_message = "name must be the vault's short name, not an Azure Resource ID. A value beginning with /subscriptions/ means a sibling module's id output was wired where its name output belongs."
  }
}

variable "resource_group_name" {
  description = <<-EOT
    The resource group holding the NetApp account.

    **Naming rule (enforced by the provider, mirrored here):** 1 to 90 characters; letters, digits, hyphens,
    underscores, periods and parentheses; may not end with a period.

    Immutable: changing this forces a new backup vault to be created.
  EOT
  type        = string

  validation {
    condition     = length(var.resource_group_name) > 0 && length(var.resource_group_name) <= 90
    error_message = "resource_group_name must not be blank and may not exceed 90 characters."
  }

  validation {
    condition     = !endswith(var.resource_group_name, ".")
    error_message = "resource_group_name may not end with a period."
  }

  validation {
    condition     = can(regex("^[-0-9A-Za-z_.()]+$", var.resource_group_name))
    error_message = "resource_group_name may contain only letters, digits, hyphens, underscores, periods and parentheses."
  }

  validation {
    condition     = !startswith(lower(trimspace(var.resource_group_name)), "/subscriptions/")
    error_message = "resource_group_name must be the group's short name, not an Azure Resource ID. A value beginning with /subscriptions/ means a resource-group module's id output was wired where its name output belongs."
  }
}

variable "account_name" {
  description = <<-EOT
    The name of the NetApp account this backup vault belongs to. Wire this from
    `terraform-azurerm-netapp-account`'s `name` output.

    Note this takes the account **name**, not its Resource ID - the addressing pattern shared by the pool, volume,
    snapshot and backup resources in this family.

    **Naming rule (enforced by the provider, mirrored here):** 3 to 64 characters of letters, digits, underscores or
    hyphens, with **no constraint on the first character** - an account name may legitimately begin with a hyphen or an
    underscore, so no such check is imposed here.

    Immutable: changing this forces a new backup vault to be created.
  EOT
  type        = string

  validation {
    condition     = length(var.account_name) >= 3 && length(var.account_name) <= 64
    error_message = "account_name must be between 3 and 64 characters in length."
  }

  validation {
    condition     = can(regex("^[-_0-9A-Za-z]+$", var.account_name))
    error_message = "account_name may contain only letters, digits, underscores or hyphens."
  }

  validation {
    condition     = !startswith(lower(trimspace(var.account_name)), "/subscriptions/")
    error_message = "account_name must be the account's short name, not an Azure Resource ID. A value beginning with /subscriptions/ means the account module's id output was wired where its name output belongs."
  }
}

variable "location" {
  description = <<-EOT
    The Azure region for the backup vault. Use the same region as the NetApp account and the volumes whose backups
    land here - a backup can only be restored to a new volume **within its own region**, so a vault in a different
    region is not a cross-region disaster-recovery mechanism.

    The provider normalizes this value, so `"East US"`, `"eastus"` and `"EastUS"` are all accepted and resolve to the
    same region. No casing or spacing rule is imposed here, because imposing one would reject input the provider
    accepts.

    This is the vault's ARM location only. The physical placement and storage tier of the backup DATA are managed by
    the service and cannot be chosen or changed.

    Immutable: changing this forces a new backup vault to be created - which, as above, does not move existing
    backups.
  EOT
  type        = string

  validation {
    condition     = length(trimspace(var.location)) > 0
    error_message = "location must not be blank."
  }

  validation {
    condition     = !startswith(lower(trimspace(var.location)), "/subscriptions/")
    error_message = "location must be an Azure region name such as \"eastus\", not an Azure Resource ID. A value beginning with /subscriptions/ means a sibling module's id output was wired where its location output belongs."
  }
}

# ---------------------------------------------------------------------------------------------------------------------
# Universal tail
#
# This resource has no configuration surface beyond its addressing: no redundancy setting, no retention, no
# immutability lock, no storage tier. Retention is decided by the backup POLICY, and the backup data's placement and
# encryption are service-managed. That is worth knowing before reaching for a hardening option that does not exist
# here. `tags` is the only argument the provider will update in place.
# ---------------------------------------------------------------------------------------------------------------------

variable "tags" {
  description = <<-EOT
    A map of tags applied to the backup vault. A useful place to record which workload's backups land here, since the
    vault itself carries no other descriptive surface - and the only argument on this resource that can be changed
    without replacing it.

    Azure limits: at most 50 tag pairs per resource; a tag name is 1 to 512 characters and may not contain
    `<`, `>`, `%`, `&`, backslash, `?` or `/`; a tag value is at most 256 characters and may contain any character.

    Tags are stored as plain text and are exposed through cost reports, deployment history and exported templates.
    Do not put member, borrower or account identifiers in them.
  EOT
  type        = map(string)
  default     = {}

  validation {
    condition     = length(var.tags) <= 50
    error_message = "tags may contain at most 50 name-value pairs - the Azure limit for a single resource."
  }

  validation {
    condition     = alltrue([for k in keys(var.tags) : length(k) >= 1 && length(k) <= 512])
    error_message = "each tag name must be between 1 and 512 characters in length."
  }

  validation {
    condition     = alltrue([for k in keys(var.tags) : !can(regex("[<>%&\\\\?/]", k))])
    error_message = "a tag name may not contain any of the characters < > % & \\ ? /."
  }

  validation {
    condition     = alltrue([for v in values(var.tags) : length(v) <= 256])
    error_message = "each tag value may be at most 256 characters in length."
  }
}

variable "timeouts" {
  description = <<-EOT
    Optional operation timeouts (Go duration strings, e.g. "90m" or "2h").
      create = provider default 90m
      read   = provider default 5m
      update = provider default 120m
      delete = provider default 120m

    These defaults are unusually long for a resource with four arguments, and the reason is the destroy path rather
    than the create path. Deleting a vault first drains it: the provider lists the vault's backups and, when the
    caller has enabled the provider's delete-backups feature, deletes each one with up to 120 attempts at 30-second
    intervals while backup transfers finish, then retries the whole vault delete up to 5 times. Lower `delete` at your
    own risk - a timeout mid-drain leaves the vault partially emptied.

    Note that Terraform silently discards any key not declared here, so a typo in a timeout name produces no error.
  EOT
  type = object({
    create = optional(string)
    read   = optional(string)
    update = optional(string)
    delete = optional(string)
  })
  default = null

  validation {
    condition     = var.timeouts == null || var.timeouts.create == null || !can(regex("^[0-9.]+$", var.timeouts.create))
    error_message = "timeouts.create must be a Go duration string carrying a unit, such as \"90m\" or \"1h30m\". A bare number like \"90\" is not a duration."
  }

  validation {
    condition     = var.timeouts == null || var.timeouts.read == null || !can(regex("^[0-9.]+$", var.timeouts.read))
    error_message = "timeouts.read must be a Go duration string carrying a unit, such as \"5m\". A bare number like \"300\" is not a duration."
  }

  validation {
    condition     = var.timeouts == null || var.timeouts.update == null || !can(regex("^[0-9.]+$", var.timeouts.update))
    error_message = "timeouts.update must be a Go duration string carrying a unit, such as \"2h\". A bare number like \"120\" is not a duration."
  }

  validation {
    condition     = var.timeouts == null || var.timeouts.delete == null || !can(regex("^[0-9.]+$", var.timeouts.delete))
    error_message = "timeouts.delete must be a Go duration string carrying a unit, such as \"2h\". A bare number like \"120\" is not a duration."
  }
}
