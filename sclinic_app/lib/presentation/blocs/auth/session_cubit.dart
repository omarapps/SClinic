import 'package:drift/drift.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/security/role_permission_service.dart';
import '../../../core/security/secret_hasher.dart';
import '../../../data/local/daos/treasury_dao.dart';
import '../../../data/local/database.dart';
import '../../../domain/enums/sclinic_enums.dart';

class SessionState extends Equatable {
  const SessionState({
    this.isLoading = false,
    this.currentUser,
    this.assignedCashbox,
    this.openShift,
    this.availableUsers = const [],
    this.errorMessage,
  });

  final bool isLoading;
  final User? currentUser;
  final Cashbox? assignedCashbox;
  final Shift? openShift;
  final List<User> availableUsers;
  final String? errorMessage;

  bool get isAuthenticated => currentUser != null;

  UserRole? get role =>
      currentUser != null ? UserRole.fromDbValue(currentUser!.role) : null;

  SessionState copyWith({
    bool? isLoading,
    User? currentUser,
    bool clearUser = false,
    Cashbox? assignedCashbox,
    bool clearCashbox = false,
    Shift? openShift,
    bool clearShift = false,
    List<User>? availableUsers,
    String? errorMessage,
  }) {
    return SessionState(
      isLoading: isLoading ?? this.isLoading,
      currentUser: clearUser ? null : (currentUser ?? this.currentUser),
      assignedCashbox:
          clearCashbox ? null : (assignedCashbox ?? this.assignedCashbox),
      openShift: clearShift ? null : (openShift ?? this.openShift),
      availableUsers: availableUsers ?? this.availableUsers,
      errorMessage: errorMessage,
    );
  }

  @override
  List<Object?> get props => [
        isLoading,
        currentUser,
        assignedCashbox,
        openShift,
        availableUsers,
        errorMessage,
      ];
}

class SessionCubit extends Cubit<SessionState> {
  SessionCubit({
    required this._treasuryDao,
    required this._permissionService,
  }) : super(const SessionState());

  final TreasuryDao _treasuryDao;
  final RolePermissionService _permissionService;

  Future<void> loadUsers() async {
    try {
      final users =
          (await _treasuryDao.listUsers()).where((u) => u.isActive).toList();
      emit(state.copyWith(availableUsers: users));
    } catch (e) {
      emit(state.copyWith(errorMessage: 'تعذر تحميل المستخدمين: $e'));
    }
  }

  void setStartupError(String message) =>
      emit(state.copyWith(errorMessage: message));

  void clearError() {
    if (state.errorMessage != null) {
      emit(state.copyWith(errorMessage: null));
    }
  }

  Future<bool> loginWithCredentials({
    required String username,
    required String password,
  }) async {
    emit(state.copyWith(isLoading: true));
    final user = await _treasuryDao.getUserByUsername(username.trim());
    if (user == null ||
        !user.isActive ||
        !SecretHasher.verifySecret(password, user.passwordHash)) {
      emit(
        state.copyWith(
          isLoading: false,
          errorMessage: 'اسم المستخدم أو كلمة المرور غير صحيحة',
        ),
      );
      return false;
    }
    await _activateUser(user);
    return true;
  }

  Future<bool> loginWithPin({
    required int userId,
    required String pin,
  }) async {
    emit(state.copyWith(isLoading: true));
    final user = await _treasuryDao.getUserById(userId);
    if (user == null ||
        !user.isActive ||
        !SecretHasher.verifySecret(pin, user.pinHash)) {
      emit(
        state.copyWith(
          isLoading: false,
          errorMessage: 'رمز الدخول (PIN) غير صحيح',
        ),
      );
      return false;
    }
    await _activateUser(user);
    return true;
  }

  Future<void> setAuthenticatedUser(User user) => _activateUser(user);

  Future<void> _activateUser(User user) async {
    final users =
        (await _treasuryDao.listUsers()).where((u) => u.isActive).toList();
    Cashbox? cashbox;
    if (user.assignedCashboxId != null) {
      cashbox = await _treasuryDao.getCashboxById(user.assignedCashboxId!);
    }
    final openShift = await _treasuryDao.getOpenShiftForUser(user.id);
    emit(
      state.copyWith(
        isLoading: false,
        currentUser: user,
        assignedCashbox: cashbox,
        clearCashbox: cashbox == null,
        openShift: openShift,
        clearShift: openShift == null,
        availableUsers: users,
      ),
    );
  }

  Future<void> refreshSessionContext() async {
    final user = state.currentUser;
    if (user == null) {
      await loadUsers();
      return;
    }
    final fresh = await _treasuryDao.getUserById(user.id);
    if (fresh != null) {
      await _activateUser(fresh);
    }
  }

  void logout() {
    emit(
      state.copyWith(
        clearUser: true,
        clearCashbox: true,
        clearShift: true,
      ),
    );
  }

  Future<void> updateCurrentPassword(String newPassword) async {
    final user = state.currentUser;
    if (user == null) return;
    await _treasuryDao.updateUser(
      user.id,
      UsersCompanion(
        passwordHash: Value(SecretHasher.hashSecret(newPassword)),
        mustChangePassword: const Value(false),
        updatedAt: Value(DateTime.now()),
      ),
    );
    await refreshSessionContext();
  }

  bool can(AppCapability capability) {
    final user = state.currentUser;
    if (user == null) return false;
    return _permissionService.hasUserCapability(user, capability);
  }
}
