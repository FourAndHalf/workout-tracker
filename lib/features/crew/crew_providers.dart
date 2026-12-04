import 'dart:async';

import 'package:flutter_riverpod/legacy.dart';

import '../../data/models/crew_model.dart';
import '../../data/repositories/crew_cache_repository.dart';
import '../../data/repositories/milestone_token_repository.dart';
import '../../main.dart';
import '../../services/connectivity_monitor.dart';
import '../../services/crew_service.dart';
import '../../services/crew_sync_service.dart';

class CrewState {
  final bool isLoading;
  final bool isSyncing;
  final bool isConfigured;
  final bool isOffline;
  final String? currentUserId;
  final String displayName;
  final List<CrewGroup> groups;
  final String? selectedGroupId;
  final List<CrewMember> members;
  final List<CrewActivity> activities;
  final int pendingSyncCount;
  final int pendingWorkoutCount;
  final int pendingReactionCount;
  final Set<String> pendingReactionKeys;
  final DateTime? lastSyncedAt;
  final bool isShowingCachedData;
  final String? errorMessage;
  final int localTotalWorkouts;
  final List<int> localEarnedMilestones;

  const CrewState({
    this.isLoading = true,
    this.isSyncing = false,
    this.isConfigured = false,
    this.isOffline = false,
    this.currentUserId,
    this.displayName = '',
    this.groups = const [],
    this.selectedGroupId,
    this.members = const [],
    this.activities = const [],
    this.pendingSyncCount = 0,
    this.pendingWorkoutCount = 0,
    this.pendingReactionCount = 0,
    this.pendingReactionKeys = const {},
    this.lastSyncedAt,
    this.isShowingCachedData = false,
    this.errorMessage,
    this.localTotalWorkouts = 0,
    this.localEarnedMilestones = const [],
  });

  CrewGroup? get selectedGroup {
    if (groups.isEmpty) return null;
    for (final group in groups) {
      if (group.id == selectedGroupId) return group;
    }
    return groups.first;
  }

  bool get isSelectedGroupOwner =>
      selectedGroup != null &&
      currentUserId != null &&
      selectedGroup!.ownerId == currentUserId;

  CrewState copyWith({
    bool? isLoading,
    bool? isSyncing,
    bool? isConfigured,
    bool? isOffline,
    String? currentUserId,
    String? displayName,
    List<CrewGroup>? groups,
    String? selectedGroupId,
    bool clearSelectedGroup = false,
    List<CrewMember>? members,
    List<CrewActivity>? activities,
    int? pendingSyncCount,
    int? pendingWorkoutCount,
    int? pendingReactionCount,
    Set<String>? pendingReactionKeys,
    DateTime? lastSyncedAt,
    bool clearLastSyncedAt = false,
    bool? isShowingCachedData,
    String? errorMessage,
    bool clearError = false,
    int? localTotalWorkouts,
    List<int>? localEarnedMilestones,
  }) => CrewState(
    isLoading: isLoading ?? this.isLoading,
    isSyncing: isSyncing ?? this.isSyncing,
    isConfigured: isConfigured ?? this.isConfigured,
    isOffline: isOffline ?? this.isOffline,
    currentUserId: currentUserId ?? this.currentUserId,
    displayName: displayName ?? this.displayName,
    groups: groups ?? this.groups,
    selectedGroupId: clearSelectedGroup
        ? null
        : (selectedGroupId ?? this.selectedGroupId),
    members: members ?? this.members,
    activities: activities ?? this.activities,
    pendingSyncCount: pendingSyncCount ?? this.pendingSyncCount,
    pendingWorkoutCount: pendingWorkoutCount ?? this.pendingWorkoutCount,
    pendingReactionCount: pendingReactionCount ?? this.pendingReactionCount,
    pendingReactionKeys: pendingReactionKeys ?? this.pendingReactionKeys,
    lastSyncedAt: clearLastSyncedAt
        ? null
        : (lastSyncedAt ?? this.lastSyncedAt),
    isShowingCachedData: isShowingCachedData ?? this.isShowingCachedData,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    localTotalWorkouts: localTotalWorkouts ?? this.localTotalWorkouts,
    localEarnedMilestones: localEarnedMilestones ?? this.localEarnedMilestones,
  );
}

class CrewNotifier extends StateNotifier<CrewState> {
  final CrewService _service;
  final CrewSyncService _syncService;
  final CrewCacheRepository _cacheRepo;
  final ConnectivityMonitor _connectivity;
  final MilestoneTokenRepository? _milestoneRepo;

  StreamSubscription<CrewSyncStatus>? _syncSub;
  StreamSubscription<bool>? _connectivitySub;
  Future<void>? _activeLoad;
  int _selectionEpoch = 0;

  CrewNotifier(
    this._service,
    this._syncService,
    this._cacheRepo,
    this._connectivity, {
    MilestoneTokenRepository? milestoneRepo,
    bool autoLoad = true,
  }) : _milestoneRepo = milestoneRepo,
       super(CrewState(isConfigured: _service.isConfigured)) {
    _syncSub = _syncService.statusStream.listen(_handleSyncStatus);
    _connectivitySub = _connectivity.onConnectivityChanged.listen(
      _handleConnectivityChanged,
    );
    if (autoLoad) {
      unawaited(load());
    }
  }

  @override
  void dispose() {
    unawaited(_syncSub?.cancel());
    unawaited(_connectivitySub?.cancel());
    _syncSub = null;
    _connectivitySub = null;
    super.dispose();
  }

  void _handleSyncStatus(CrewSyncStatus status) {
    if (!mounted) return;
    state = state.copyWith(
      pendingWorkoutCount: status.pendingWorkouts,
      pendingReactionCount: status.pendingReactions,
      pendingSyncCount: status.pendingTotal,
      pendingReactionKeys: status.pendingReactionKeys,
    );
    if (status.uploadedTotal > 0 && _activeLoad == null) {
      unawaited(load(flushOutbox: false));
    }
  }

  void _handleConnectivityChanged(bool online) {
    if (!mounted) return;
    if (online) {
      if (state.groups.isNotEmpty || state.pendingSyncCount > 0) {
        unawaited(load(flushOutbox: true));
      } else if (state.isOffline) {
        state = state.copyWith(isOffline: false, clearError: true);
      }
    } else {
      state = state.copyWith(
        isOffline: true,
        isShowingCachedData: state.groups.isNotEmpty,
      );
    }
  }

  Future<({int totalWorkouts, List<int> milestones})?>
  _loadLocalMilestones() async {
    final repo = _milestoneRepo;
    if (repo == null) return null;
    try {
      final collection = await repo.loadCollection();
      return (
        totalWorkouts: collection.totalWorkouts,
        milestones: [
          for (final token in collection.earnedTokens)
            token.spec.milestoneCount,
        ],
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _syncLocalMilestonesToGroups(
    List<String> groupIds, {
    ({int totalWorkouts, List<int> milestones})? localSnapshot,
  }) async {
    if (!_service.isConfigured || groupIds.isEmpty) return;
    final snapshot = localSnapshot ?? await _loadLocalMilestones();
    if (snapshot == null) return;
    if (snapshot.totalWorkouts <= 0 && snapshot.milestones.isEmpty) return;
    for (final groupId in groupIds) {
      try {
        await _service.syncMemberMilestones(
          groupId: groupId,
          totalWorkouts: snapshot.totalWorkouts,
          earnedMilestones: snapshot.milestones,
        );
      } catch (_) {
        // Best-effort milestone sync; ignore schema-lag or transient errors.
      }
    }
  }

  Future<void> load({bool flushOutbox = true}) async {
    final inFlight = _activeLoad;
    if (inFlight != null) {
      await inFlight;
      if (!flushOutbox || !mounted) return;
    }

    final future = _loadImpl(flushOutbox: flushOutbox);
    _activeLoad = future;
    try {
      await future;
    } finally {
      if (identical(_activeLoad, future)) {
        _activeLoad = null;
      }
    }
  }

  Future<void> _loadImpl({required bool flushOutbox}) async {
    final loadEpoch = _selectionEpoch;
    final prefs = await safeSharedPreferences();
    final savedName = prefs?.getString(crewDisplayNamePrefKey) ?? '';
    final savedSelectedId = prefs?.getString(crewSelectedGroupIdPrefKey);

    final pendingWorkouts = await _syncService.pendingWorkoutCount();
    final pendingRows = await _syncService.getPendingReactions();
    final pendingReactions = pendingRows.length;
    final pendingTotal = pendingWorkouts + pendingReactions;
    final pendingKeys = {
      for (final r in pendingRows) crewReactionKey(r.activityId, r.emoji),
    };

    final cachedUid =
        _service.currentUserId ?? await _cacheRepo.getCachedUserId();
    final cachedGroups = await _cacheRepo.getGroups();

    final preferred = state.selectedGroupId ?? savedSelectedId;
    String? cachedActiveId;
    if (cachedGroups.isNotEmpty) {
      if (preferred != null && cachedGroups.any((g) => g.id == preferred)) {
        cachedActiveId = preferred;
      } else if (preferred == null) {
        cachedActiveId = cachedGroups.first.id;
      }
    }
    final fallbackCachedActiveId =
        cachedActiveId ??
        (cachedGroups.isNotEmpty ? cachedGroups.first.id : null);

    final cachedMembers = fallbackCachedActiveId == null
        ? const <CrewMember>[]
        : (await _cacheRepo.getMembers(fallbackCachedActiveId)).members;
    final cachedFeed = fallbackCachedActiveId == null
        ? const <CrewActivity>[]
        : (await _cacheRepo.getFeed(fallbackCachedActiveId)).activities;
    final cachedUpdatedAt = fallbackCachedActiveId == null
        ? null
        : await _cacheRepo.getGroupUpdatedAt(fallbackCachedActiveId);
    final overlaidCachedFeed = _cacheRepo.applyPendingReactions(
      cachedFeed,
      pendingRows,
      cachedUid,
    );
    final localSnapshot = await _loadLocalMilestones();

    final online = await _connectivity.isOnline;

    if (!_service.isConfigured) {
      if (!mounted || _selectionEpoch != loadEpoch) return;
      state = state.copyWith(
        isLoading: false,
        isSyncing: false,
        isConfigured: false,
        isOffline: !online,
        currentUserId: cachedUid,
        displayName: savedName,
        groups: cachedGroups,
        selectedGroupId: fallbackCachedActiveId,
        clearSelectedGroup: fallbackCachedActiveId == null,
        members: cachedMembers,
        activities: overlaidCachedFeed,
        pendingWorkoutCount: pendingWorkouts,
        pendingReactionCount: pendingReactions,
        pendingSyncCount: pendingTotal,
        pendingReactionKeys: pendingKeys,
        lastSyncedAt: cachedUpdatedAt,
        isShowingCachedData: cachedGroups.isNotEmpty,
        clearError: true,
        localTotalWorkouts: localSnapshot?.totalWorkouts,
        localEarnedMilestones: localSnapshot?.milestones,
      );
      return;
    }

    if (!online) {
      if (!mounted || _selectionEpoch != loadEpoch) return;
      state = state.copyWith(
        isLoading: false,
        isSyncing: false,
        isConfigured: true,
        isOffline: true,
        currentUserId: cachedUid,
        displayName: savedName,
        groups: cachedGroups,
        selectedGroupId: fallbackCachedActiveId,
        clearSelectedGroup: fallbackCachedActiveId == null,
        members: cachedMembers,
        activities: overlaidCachedFeed,
        pendingWorkoutCount: pendingWorkouts,
        pendingReactionCount: pendingReactions,
        pendingSyncCount: pendingTotal,
        pendingReactionKeys: pendingKeys,
        lastSyncedAt: cachedUpdatedAt,
        isShowingCachedData: cachedGroups.isNotEmpty,
        clearError: true,
        localTotalWorkouts: localSnapshot?.totalWorkouts,
        localEarnedMilestones: localSnapshot?.milestones,
      );
      return;
    }

    if (!mounted) return;
    if (_selectionEpoch == loadEpoch) {
      final preservedSelectedId = preferred ?? cachedActiveId;
      state = state.copyWith(
        isLoading: state.groups.isEmpty && cachedGroups.isEmpty,
        isSyncing: true,
        isConfigured: true,
        currentUserId: cachedUid,
        displayName: savedName,
        groups: cachedGroups.isNotEmpty ? cachedGroups : state.groups,
        selectedGroupId: preservedSelectedId,
        members: cachedActiveId != null && cachedMembers.isNotEmpty
            ? cachedMembers
            : state.members,
        activities: cachedActiveId != null && overlaidCachedFeed.isNotEmpty
            ? overlaidCachedFeed
            : state.activities,
        pendingWorkoutCount: pendingWorkouts,
        pendingReactionCount: pendingReactions,
        pendingSyncCount: pendingTotal,
        pendingReactionKeys: pendingKeys,
        lastSyncedAt: cachedUpdatedAt ?? state.lastSyncedAt,
        isShowingCachedData: cachedGroups.isNotEmpty,
        clearError: true,
        localTotalWorkouts: localSnapshot?.totalWorkouts,
        localEarnedMilestones: localSnapshot?.milestones,
      );
    }

    try {
      if (flushOutbox) {
        await _syncService.flushPending(ignoreBackoff: true);
      }
      final uid = await _service.ensureSignedIn();
      await _cacheRepo.saveCachedUserId(uid);

      final groups = await _service.listMyGroups();
      await _syncService.cacheJoinedGroupIds([for (final g in groups) g.id]);
      await _cacheRepo.saveGroups(groups);
      await _syncLocalMilestonesToGroups(
        [for (final g in groups) g.id],
        localSnapshot: localSnapshot,
      );

      String? activeId;
      if (groups.isNotEmpty) {
        final targetPreferred = (_selectionEpoch == loadEpoch)
            ? (preferred ?? state.selectedGroupId ?? savedSelectedId)
            : (state.selectedGroupId ?? savedSelectedId);
        activeId = groups.any((g) => g.id == targetPreferred)
            ? targetPreferred
            : groups.first.id;
      }

      final members = activeId == null
          ? const <CrewMember>[]
          : await _service.fetchMembers(activeId);
      final activities = activeId == null
          ? const <CrewActivity>[]
          : await _service.fetchFeed(activeId);
      if (activeId != null) {
        await _cacheRepo.saveMembers(activeId, members);
        await _cacheRepo.saveFeed(activeId, activities);
      }

      final remWorkouts = await _syncService.pendingWorkoutCount();
      final remRows = await _syncService.getPendingReactions();
      final remReactions = remRows.length;
      final remKeys = {
        for (final r in remRows) crewReactionKey(r.activityId, r.emoji),
      };
      final overlaid = _cacheRepo.applyPendingReactions(
        activities,
        remRows,
        uid,
      );

      if (!mounted) return;
      if (_selectionEpoch != loadEpoch) {
        // A newer selectGroup/leave/create happened while load was in flight;
        // refresh group list and counts without overwriting the newer selection.
        state = state.copyWith(
          isLoading: false,
          isSyncing: false,
          isOffline: false,
          currentUserId: uid,
          groups: groups,
          pendingWorkoutCount: remWorkouts,
          pendingReactionCount: remReactions,
          pendingSyncCount: remWorkouts + remReactions,
          pendingReactionKeys: remKeys,
          clearError: true,
          localTotalWorkouts: localSnapshot?.totalWorkouts,
          localEarnedMilestones: localSnapshot?.milestones,
        );
        return;
      }

      state = state.copyWith(
        isLoading: false,
        isSyncing: false,
        isOffline: false,
        currentUserId: uid,
        groups: groups,
        selectedGroupId: activeId,
        clearSelectedGroup: activeId == null,
        members: members,
        activities: overlaid,
        pendingWorkoutCount: remWorkouts,
        pendingReactionCount: remReactions,
        pendingSyncCount: remWorkouts + remReactions,
        pendingReactionKeys: remKeys,
        lastSyncedAt: DateTime.now(),
        isShowingCachedData: false,
        clearError: true,
        localTotalWorkouts: localSnapshot?.totalWorkouts,
        localEarnedMilestones: localSnapshot?.milestones,
      );
    } catch (error) {
      final remWorkouts = await _syncService.pendingWorkoutCount();
      final remRows = await _syncService.getPendingReactions();
      final remReactions = remRows.length;
      final remKeys = {
        for (final r in remRows) crewReactionKey(r.activityId, r.emoji),
      };
      final offline =
          isOfflineCrewError(error) || !(await _connectivity.isOnline);
      if (!mounted || _selectionEpoch != loadEpoch) return;
      state = state.copyWith(
        isLoading: false,
        isSyncing: false,
        isOffline: offline,
        pendingWorkoutCount: remWorkouts,
        pendingReactionCount: remReactions,
        pendingSyncCount: remWorkouts + remReactions,
        pendingReactionKeys: remKeys,
        isShowingCachedData: state.groups.isNotEmpty,
        errorMessage: friendlyCrewError(error, action: 'sync your crew'),
      );
    }
  }

  Future<void> selectGroup(String groupId) async {
    if (groupId == state.selectedGroupId) return;
    final epoch = ++_selectionEpoch;

    final prefs = await safeSharedPreferences();
    await prefs?.setString(crewSelectedGroupIdPrefKey, groupId);
    if (!mounted || _selectionEpoch != epoch) return;

    final uid =
        state.currentUserId ??
        _service.currentUserId ??
        await _cacheRepo.getCachedUserId();
    final cachedMembers = (await _cacheRepo.getMembers(groupId)).members;
    final cachedFeed = (await _cacheRepo.getFeed(groupId)).activities;
    final cachedUpdatedAt = await _cacheRepo.getGroupUpdatedAt(groupId);
    final pendingRows = await _syncService.getPendingReactions();
    final overlaidCached = _cacheRepo.applyPendingReactions(
      cachedFeed,
      pendingRows,
      uid,
    );

    if (!mounted || _selectionEpoch != epoch) return;
    state = state.copyWith(
      selectedGroupId: groupId,
      members: cachedMembers,
      activities: overlaidCached,
      lastSyncedAt: cachedUpdatedAt,
      isShowingCachedData: true,
      isSyncing: true,
      clearError: true,
    );

    final online = await _connectivity.isOnline;
    if (!mounted || _selectionEpoch != epoch) return;
    if (!_service.isConfigured || !online) {
      state = state.copyWith(
        isSyncing: false,
        isOffline: !online,
        isShowingCachedData: true,
      );
      return;
    }

    try {
      final members = await _service.fetchMembers(groupId);
      final activities = await _service.fetchFeed(groupId);
      await _cacheRepo.saveMembers(groupId, members);
      await _cacheRepo.saveFeed(groupId, activities);

      final latestPending = await _syncService.getPendingReactions();
      final overlaid = _cacheRepo.applyPendingReactions(
        activities,
        latestPending,
        uid,
      );

      if (!mounted || _selectionEpoch != epoch) return;
      state = state.copyWith(
        isSyncing: false,
        isOffline: false,
        members: members,
        activities: overlaid,
        lastSyncedAt: DateTime.now(),
        isShowingCachedData: false,
        clearError: true,
      );
    } catch (error) {
      final offline =
          isOfflineCrewError(error) || !(await _connectivity.isOnline);
      if (!mounted || _selectionEpoch != epoch) return;
      state = state.copyWith(
        isSyncing: false,
        isOffline: offline,
        isShowingCachedData: true,
        errorMessage: friendlyCrewError(error, action: 'load group activity'),
      );
    }
  }

  Future<CrewGroup> createGroup({
    required String name,
    required String displayName,
  }) async {
    if (!(await _connectivity.isOnline)) {
      throw const CrewOfflineException(
        "You're offline. Connect to the internet to create a group.",
      );
    }
    try {
      final group = await _service.createGroup(
        name: name,
        displayName: displayName,
      );
      await _syncService.saveDisplayName(displayName);
      await _cacheRepo.saveCachedUserId(_service.currentUserId);
      await _syncLocalMilestonesToGroups([group.id]);
      final prefs = await safeSharedPreferences();
      await prefs?.setString(crewSelectedGroupIdPrefKey, group.id);
      _selectionEpoch++;
      if (mounted) {
        state = state.copyWith(
          selectedGroupId: group.id,
          displayName: displayName.trim(),
          currentUserId: _service.currentUserId ?? state.currentUserId,
        );
      }
      await load(flushOutbox: true);
      return group;
    } catch (error) {
      if (error is CrewException) rethrow;
      throw CrewException(friendlyCrewError(error, action: 'create a group'));
    }
  }

  Future<CrewGroup> joinGroup({
    required String inviteCode,
    required String displayName,
  }) async {
    if (!(await _connectivity.isOnline)) {
      throw const CrewOfflineException(
        "You're offline. Connect to the internet to join a group.",
      );
    }
    try {
      final group = await _service.joinGroup(
        inviteCode: inviteCode,
        displayName: displayName,
      );
      await _syncService.saveDisplayName(displayName);
      await _cacheRepo.saveCachedUserId(_service.currentUserId);
      await _syncLocalMilestonesToGroups([group.id]);
      final prefs = await safeSharedPreferences();
      await prefs?.setString(crewSelectedGroupIdPrefKey, group.id);
      _selectionEpoch++;
      if (mounted) {
        state = state.copyWith(
          selectedGroupId: group.id,
          displayName: displayName.trim(),
          currentUserId: _service.currentUserId ?? state.currentUserId,
        );
      }
      await load(flushOutbox: true);
      return group;
    } catch (error) {
      if (error is CrewException) rethrow;
      throw CrewException(friendlyCrewError(error, action: 'join this group'));
    }
  }

  Future<void> toggleReaction(String activityId, String emoji) async {
    final selectedGroup = state.selectedGroup;
    if (selectedGroup == null) return;

    final uid =
        state.currentUserId ??
        _service.currentUserId ??
        await _cacheRepo.getCachedUserId();
    if (uid == null || uid.isEmpty) return;

    CrewActivity? target;
    for (final activity in state.activities) {
      if (activity.id == activityId) {
        target = activity;
        break;
      }
    }
    if (target == null) return;

    final desiredPresent = !target.hasReacted(emoji, uid);
    final optimistic = [
      for (final activity in state.activities)
        if (activity.id != activityId)
          activity
        else
          _setLocalReaction(activity, uid, emoji, desiredPresent),
    ];

    final key = crewReactionKey(activityId, emoji);
    state = state.copyWith(
      currentUserId: uid,
      activities: optimistic,
      pendingReactionKeys: {...state.pendingReactionKeys, key},
    );

    await _syncService.enqueueReaction(
      groupId: selectedGroup.id,
      activityId: activityId,
      emoji: emoji,
      desiredPresent: desiredPresent,
    );

    if (!mounted) return;
    final workouts = await _syncService.pendingWorkoutCount();
    final reactions = await _syncService.pendingReactionCount();
    final keys = await _syncService.pendingReactionKeys();
    if (!mounted) return;
    state = state.copyWith(
      pendingWorkoutCount: workouts,
      pendingReactionCount: reactions,
      pendingSyncCount: workouts + reactions,
      pendingReactionKeys: keys,
    );
  }

  CrewActivity _setLocalReaction(
    CrewActivity activity,
    String userId,
    String emoji,
    bool present,
  ) {
    final next = [...activity.reactions];
    final idx = next.indexWhere((r) => r.userId == userId && r.emoji == emoji);
    if (present) {
      if (idx == -1) {
        next.add(
          CrewReaction(activityId: activity.id, userId: userId, emoji: emoji),
        );
      }
    } else if (idx >= 0) {
      next.removeAt(idx);
    }
    return activity.copyWith(reactions: next);
  }

  Future<void> updateDisplayName(String displayName) async {
    final trimmed = displayName.trim();
    if (trimmed.isEmpty) return;
    if (!(await _connectivity.isOnline)) {
      throw const CrewOfflineException(
        "You're offline. Connect to the internet to update your display name.",
      );
    }
    try {
      for (final group in state.groups) {
        await _service.updateDisplayName(
          groupId: group.id,
          displayName: trimmed,
        );
      }
      await _syncService.saveDisplayName(trimmed);
      await load(flushOutbox: false);
    } catch (error) {
      if (error is CrewException) rethrow;
      throw CrewException(
        friendlyCrewError(error, action: 'update your display name'),
      );
    }
  }

  Future<String?> rotateInviteCode() async {
    final group = state.selectedGroup;
    if (group == null) return null;
    if (!(await _connectivity.isOnline)) {
      throw const CrewOfflineException(
        "You're offline. Connect to the internet to rotate the invite code.",
      );
    }
    try {
      final nextCode = await _service.rotateInviteCode(group.id);
      await load(flushOutbox: false);
      return nextCode;
    } catch (error) {
      if (error is CrewException) rethrow;
      throw CrewException(
        friendlyCrewError(error, action: 'rotate the invite code'),
      );
    }
  }

  Future<void> removeMember(String userId) async {
    final group = state.selectedGroup;
    if (group == null) return;
    if (!(await _connectivity.isOnline)) {
      throw const CrewOfflineException(
        "You're offline. Connect to the internet to remove a member.",
      );
    }
    try {
      await _service.removeMember(groupId: group.id, userId: userId);
      await load(flushOutbox: false);
    } catch (error) {
      if (error is CrewException) rethrow;
      throw CrewException(
        friendlyCrewError(error, action: 'remove this member'),
      );
    }
  }

  Future<void> leaveSelectedGroup() async {
    final group = state.selectedGroup;
    if (group == null) return;
    if (!(await _connectivity.isOnline)) {
      throw const CrewOfflineException(
        "You're offline. Connect to the internet to leave this group.",
      );
    }
    try {
      await _service.leaveGroup(group.id);
      await _cacheRepo.removeGroupData(group.id);
      final known = await _syncService.getCachedJoinedGroupIds();
      await _syncService.cacheJoinedGroupIds([
        for (final id in known)
          if (id != group.id) id,
      ]);
      final prefs = await safeSharedPreferences();
      await prefs?.remove(crewSelectedGroupIdPrefKey);
      _selectionEpoch++;
      if (mounted) {
        state = state.copyWith(clearSelectedGroup: true);
      }
      await load(flushOutbox: false);
    } catch (error) {
      if (error is CrewException) rethrow;
      throw CrewException(friendlyCrewError(error, action: 'leave this group'));
    }
  }

  Future<void> deleteAllCloudData() async {
    if (!(await _connectivity.isOnline)) {
      throw const CrewOfflineException(
        "You're offline. Connect to the internet to delete cloud group data.",
      );
    }
    try {
      await _service.deleteMyCloudData();
      await _cacheRepo.clearAll();
      await _syncService.clearOutboxes();
      await _syncService.cacheJoinedGroupIds(const []);
      final prefs = await safeSharedPreferences();
      await prefs?.remove(crewSelectedGroupIdPrefKey);
      _selectionEpoch++;
      if (mounted) {
        state = state.copyWith(
          groups: const [],
          members: const [],
          activities: const [],
          pendingWorkoutCount: 0,
          pendingReactionCount: 0,
          pendingSyncCount: 0,
          pendingReactionKeys: const {},
          isShowingCachedData: false,
          clearLastSyncedAt: true,
          clearSelectedGroup: true,
          clearError: true,
        );
      }
    } catch (error) {
      if (error is CrewException) rethrow;
      throw CrewException(
        friendlyCrewError(error, action: 'delete cloud group data'),
      );
    }
  }
}

final crewProvider = StateNotifierProvider<CrewNotifier, CrewState>((ref) {
  MilestoneTokenRepository? milestoneRepo;
  try {
    milestoneRepo = ref.watch(milestoneTokenRepositoryProvider);
  } catch (_) {
    milestoneRepo = null;
  }
  return CrewNotifier(
    ref.watch(crewServiceProvider),
    ref.watch(crewSyncServiceProvider),
    ref.watch(crewCacheRepositoryProvider),
    ref.watch(connectivityMonitorProvider),
    milestoneRepo: milestoneRepo,
  );
});
