/// Signed-in account used by quotation API calls.
class AppSession {
  AppSession._();

  static String clientCode = '';
  static String userId = '';
  static String token = '';
  static int branchId = 0;
  static int branchNo = 0;
  static int employeeId = 0;
  static int companyId = 0;
  static int roleId = 0;
  static String roleName = '';
  static String employeeName = '';
  static String branchName = '';

  static void apply({
    required String clientCode,
    required String userId,
    required String token,
    int? branchId,
    int? branchNo,
    int? employeeId,
    int? companyId,
    int? roleId,
    String roleName = '',
    String employeeName = '',
    String branchName = '',
  }) {
    AppSession.clientCode = clientCode.trim();
    AppSession.userId = userId.trim();
    AppSession.branchName = branchName.trim();
    AppSession.roleName = roleName.trim();
    AppSession.employeeName = employeeName.trim();
    AppSession.token = token.trim();
    if (branchId != null) AppSession.branchId = branchId;
    if (branchNo != null) AppSession.branchNo = branchNo;
    if (employeeId != null) AppSession.employeeId = employeeId;
    if (companyId != null) AppSession.companyId = companyId;
    if (roleId != null) AppSession.roleId = roleId;
  }

  static void clear() {
    clientCode = '';
    userId = '';
    token = '';
    branchId = 0;
    branchNo = 0;
    employeeId = 0;
    companyId = 0;
    roleId = 0;
    roleName = '';
    employeeName = '';
    branchName = '';
  }
}
