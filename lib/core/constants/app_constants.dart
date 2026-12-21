abstract final class AppConstants {
  static const splashDuration = Duration(seconds: 1);

  /// Same QA host used by the POS app.
  static const qaBaseUrl = 'https://qa-rfid-api.sparklerfid.net';

  static const getAllCustomers = '/api/ClientOnboarding/GetAllCustomer';
  static const getAllTaxMasterNew = '/api/ClientOnboarding/GetAllTaxMasterNew';
  static const addCustomer = '/api/ClientOnboarding/AddCustomer';
  static const getAllBranchMaster = '/api/ClientOnboarding/GetAllBranchMaster';
  static const addClientLocation = '/api/ClientOnboarding/AddClientLocation';
  static const getClientLocations = '/api/ClientOnboarding/GetClientLocations';
  static const getAllLabeledStock = '/api/ProductMaster/GetAllLabeledStock';
  static const getAllDailyRate = '/api/ProductMaster/GetAllDailyRate';
  static const updateDailyRates = '/api/ProductMaster/UpdateDailyRates';
  static const getAllQuotation = '/api/Order/GetAllQuotation';
  static const addQuotation = '/api/Order/AddQuotation';
  static const updateQuotation = '/api/Order/UpdateQuotation';
  static const deleteQuotation = '/api/Order/DeleteQuotation';
  static const getQuotationById = '/api/Order/GetQuotationById';
  static const lastQuotationNo = '/api/Order/LastQuotationNo';
  static const companyDetails = '/api/ClientOnboarding/GetAllCompanyDetails';
  static const userPermissions =
      '/api/RoleManagement/GetAllUserPermissions-Optimized';

  static const quotationPageName = 'mob_quotation';
  static const invoicePageName = 'mob_invoice';
  static const orderPageName = 'mob_order';
  static const grnPageName = 'mob_grn';

  static const deliveryPageName = 'mob_delivery_chalan';
  static const sampleOutPageName = 'mob_sample_out';
  static const sampleInPageName = 'mob_sample_in';
  static const getAllDeliveryChallan = '/api/Invoice/GetAllDeliveryChallan';
  static const addDeliveryChallan = '/api/Invoice/AddDeliveryChallan';
  static const updateDeliveryChallan = '/api/Invoice/UpdateDeliveryChallan';
  static const lastChallanNo = '/api/Invoice/GetLastChallanNo';
  static const addInvoiceNew = '/api/Invoice/AddInvoiceNew';
  static const updateInvoice = '/api/Invoice/UpdateInvoice';
  static const getInvoiceById = '/api/Invoice/GetInvoiceById';
  static const getAllInvoice = '/api/Invoice/GetAllInvoice';
  static const getAllVouchers = '/api/Accounting/GetAllVouchers';
  static const getAllAssignCoupons = '/api/Invoice/GetAllAssignCoupons';
  static const getAllOffer = '/api/Master/GetAllOffer';
  static const lastInvoiceNo = '/api/Invoice/LastInvoiceNo';
  static const lastInvoiceNoNew = '/api/Invoice/LastInvoiceNoNew';
  static const deleteInvoice = '/api/Invoice/DeleteInvoice';
  static const lastUrdNo = '/api/Invoice/GetLastURDNo';
  static const getAllPaymentMode = '/api/Invoice/GetAllPaymentMode';
  static const labelledStockByTid = '/api/ProductMaster/GetLabelledStockByTIDNumbers';
  static const updateCustomer = '/api/ClientOnboarding/UpdateCustomer';
  static const getAllPrintTemplates = '/api/PrintTemplates/GetAllPrintTemplates';
  static const getPrintTemplateById = '/api/PrintTemplates/GetPrintTemplateById';
  static const getAllOrders = '/api/Order/GetAllOrders';
  static const addCustomOrder = '/api/Order/AddCustomOrder';
  static const updateCustomOrder = '/api/Order/UpdateCustomOrder';
  static const deleteCustomOrder = '/api/Order/DeleteCustomOrder';
  static const lastOrderNo = '/api/Order/LastOrderNo';
  static const stockPageSize = 40;
  static const stockBulkSize = 15000;
  static const quotationListPageSize = 40;
  static const customerResultLimit = 40;

  static const loginPath = '/api/ClientOnboarding/ClientOnboardingLogin';
  static const rfidSyncPath = '/api/ProductMaster/GetAllRFID';
  static const addStockVerification =
      '/api/ProductMaster/AddStockVerificationBySession';
  static const addStockVerificationFile =
      '/api/ProductMaster/AddStockVerificationWithBatchFile';
  static const stockTransferTypes = '/api/ProductMaster/GetStockTransferTypes';
  static const addStockTransfer = '/api/ProductMaster/AddStockTransfer';
  static const allStockTransfers = '/api/ProductMaster/GetAllStockTransfers';
  static const cancelStockTransfer =
      '/api/ProductMaster/CancelStockTransferMasterDetails';
  static const approveStockTransfer = '/api/ProductMaster/ApproveStockTransfer';
  static const allSampleOut = '/api/Transaction/GetAllCustomerIssue';
  static const lastSampleOutNo = '/api/Transaction/GetCustLastSampleOutNo';
  static const addSampleOut = '/api/Transaction/AddCustomerIssue';
  static const updateSampleOut = '/api/Transaction/UpdateCustomerIssue';
  static const allSampleIn = '/api/Transaction/GetAllIssueItemDetails';
  static const productSyncPath =
      '/api/ProductMaster/branch-labelled-stocks/search';

  static const getAllRfidDetails = '/api/RFIDDevice/GetAllRFIDDetails';
  static const addRfidScans = '/api/RFIDDevice/AddRFID';
  static const deleteRfidByDevice = '/api/RFIDDevice/DeleteRFIDByClientAndDevice';
  static const updateDeviceUsers = '/api/ClientOnboarding/UpdateMultipleUser';
  static const stockVerificationSessions =
      '/api/ProductMaster/GetAllStockVerificationBySession';
  static const consolidatedStockReport =
      '/api/ProductMaster/GetConsolidationStockVerificationReport';
  static const insertLabelledStock = '/api/ProductMaster/InsertLabelledStock';
  static const updateLabeledStock = '/api/ProductMaster/UpdateLabeledStock';
  static const deleteLabeledStock = '/api/ProductMaster/DeleteLabeledStock';
  static const uploadProductImage = '/api/ProductMaster/UploadImagesByClientCode';
  static const getAllCategory = '/api/ProductMaster/GetAllCategory';
  static const getAllProductMaster = '/api/ProductMaster/GetAllProductMaster';
  static const getAllDesign = '/api/ProductMaster/GetAllDesign';
  static const getAllPurity = '/api/ProductMaster/GetAllPurity';
  static const getAllCounter = '/api/ClientOnboarding/GetAllCounters';
  static const getAllUrdPurchase = '/api/Invoice/GetAllURDPurchase';
  static const getAllPartyDetails = '/api/ProductMaster/GetAllPartyDetails';
  static const getAllDynamicColumnSelection = '/api/ProductMaster/GetAllDynamicColumnSelection';
  static const addPartyDetails = '/api/ProductMaster/AddPartyDetails';
  static const updatePartyDetails = '/api/ProductMaster/UpdatePartyDetails';
  static const addProductActivity = '/api/UserManagement/AddProductActivity';
  static const getAllRdPurchase = '/api/Invoice/GetAllRDPurchase';
  static const addRdPurchaseOnly = '/api/Invoice/AddRdPurchaseOnly';
  static const updateRdPurchaseOnly = '/api/Invoice/UpdateRDPurchaseOnly';
  static const addRdPurchaseItem = '/api/Invoice/AddRdPurchaseItem';
  static const updateRdPurchaseItem = '/api/Invoice/UpdateRdPurchaseItem';
  static const hardDeleteRdPurchase = '/api/Invoice/HardDeleteRDPurchase';
  static const getRdPurchaseById = '/api/Invoice/GetRDPurchaseById';
  static const getRdPurchaseItems = '/api/Invoice/GetRDPurchaseItemByPurchaseId';
  static const lastLotNumber = '/api/Invoice/LastLotNumber';
  static const getAllSku = '/api/ProductMaster/GetAllSKU';
  static const addFace = '/api/FaceLogin/AddFace';
  static const getAllFaceLogin = '/api/FaceLogin/GetAllFaceLogin';
}
