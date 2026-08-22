resource "azurerm_netapp_backup_vault" "this" {
  name                = var.name
  resource_group_name = var.resource_group_name
  account_name        = var.account_name
  location            = var.location

  tags = var.tags

  dynamic "timeouts" {
    for_each = var.timeouts != null ? [var.timeouts] : []
    content {
      create = try(timeouts.value.create, null)
      read   = try(timeouts.value.read, null)
      update = try(timeouts.value.update, null)
      delete = try(timeouts.value.delete, null)
    }
  }
}
