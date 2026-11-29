/// Permission names, the same as the server's App\Support\Permissions.
/// Use with `session.user!.can(Perm.viewStock)`.
abstract final class Perm {
  static const sell = 'sell';
  static const receive = 'receive';
  static const confirmDeliveries = 'confirm_deliveries';
  static const receiveUnconfirmed = 'receive_unconfirmed';
  static const viewStock = 'view_stock';
  static const viewCosts = 'view_costs';
  static const editPrices = 'edit_prices';
  static const createProducts = 'create_products';
  static const adjustStock = 'adjust_stock';
  static const countStock = 'count_stock';
  static const voidAnySale = 'void_any_sale';
  static const bigDiscount = 'big_discount';
  static const viewShopSales = 'view_shop_sales';
  static const manageDevices = 'manage_devices';
  static const prepareOrders = 'prepare_orders';
  static const sellOnCredit = 'sell_on_credit';
  static const manageCredit = 'manage_credit';
  static const recordExpenses = 'record_expenses';
  static const approveDeletions = 'approve_deletions';
  static const transferStock = 'transfer_stock';
  static const approveTransfers = 'approve_transfers';
  static const viewCustomers = 'view_customers';
  static const manageSettings = 'manage_settings';
}
