import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../app/app_theme.dart';
import '../../../core/ruble_amount.dart';
import '../../trips/presentation/trip_widgets.dart';
import '../application/trip_members_controller.dart';
import '../domain/trip_member.dart';
import '../domain/trip_members_repository.dart';

enum TripMembersResult { left }

class TripMembersScreen extends StatefulWidget {
  const TripMembersScreen({
    super.key,
    required this.repository,
    required this.tripName,
    required this.currentUserId,
    required this.isOrganizer,
    required this.onOpenSettlements,
    this.onInvite,
  });

  final TripMembersRepository repository;
  final String tripName;
  final String currentUserId;
  final bool isOrganizer;
  final Future<void> Function() onOpenSettlements;
  final Future<void> Function()? onInvite;

  @override
  State<TripMembersScreen> createState() => _TripMembersScreenState();
}

class _TripMembersScreenState extends State<TripMembersScreen> {
  late final _controller = TripMembersController(widget.repository);
  late Future<Map<String, int>> _balances;

  @override
  void initState() {
    super.initState();
    _balances = _loadBalances();
    unawaited(_controller.refresh());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<Map<String, int>> _loadBalances() async {
    try {
      return await widget.repository.listBalances();
    } catch (_) {
      // The roster remains readable when the separate balance request fails.
      return const {};
    }
  }

  Future<void> _refresh() async {
    final balances = _loadBalances();
    setState(() {
      _balances = balances;
    });
    await (_controller.refresh(), balances).wait;
  }

  Future<void> _openSettlements() async {
    await widget.onOpenSettlements();
    if (mounted) await _refresh();
  }

  Future<void> _selectMemberToRemove(List<TripMember> candidates) async {
    final member = candidates.length == 1
        ? candidates.single
        : await showModalBottomSheet<TripMember>(
            context: context,
            showDragHandle: true,
            isScrollControlled: true,
            useSafeArea: true,
            builder: (context) => FractionallySizedBox(
              heightFactor: 0.6,
              child: ListView(
                children: [
                  const ListTile(title: Text('Кого удалить из поездки?')),
                  for (final candidate in candidates)
                    ListTile(
                      title: Text(candidate.name),
                      onTap: () => Navigator.pop(context, candidate),
                    ),
                ],
              ),
            ),
          );
    if (mounted && member != null) await _changeMembership(member);
  }

  Future<void> _changeMembership([TripMember? member]) async {
    if (_controller.changingMembership) return;
    final leaving = member == null;
    final confirmed = await _showDialog(
      title: leaving ? 'Выйти из поездки?' : 'Удалить из поездки?',
      message: leaving
          ? 'Вы потеряете доступ к поездке. Ваши расходы и переводы останутся в истории.'
          : 'Участник «${member.name}» потеряет доступ к поездке. Его расходы и переводы останутся в истории.',
      primary: leaving ? 'Выйти из поездки' : 'Удалить из поездки',
      secondary: 'Отмена',
      destructive: true,
    );
    if (!mounted || !confirmed) return;

    try {
      if (leaving) {
        await _controller.leave();
        if (mounted) Navigator.pop(context, TripMembersResult.left);
        return;
      }
      await _controller.removeMember(member.userId);
      if (mounted) {
        final balances = _loadBalances();
        setState(() {
          _balances = balances;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Участник удалён из поездки')),
        );
      }
    } on TripMembersRequestFailure catch (failure) {
      if (mounted) await _showFailure(failure.code, leaving);
    } catch (_) {
      if (mounted) await _showFailure(null, leaving);
    }
  }

  Future<void> _showFailure(String? code, bool leaving) async {
    final (title, message) = switch (code) {
      'NONZERO_MEMBER_BALANCE' => (
        leaving ? 'У вас ненулевой баланс' : 'У участника ненулевой баланс',
        leaving ? 'Завершите взаиморасчёты, чтобы выйти из поездки.' : 'Участника можно удалить после того, как его баланс станет нулевым.',
      ),
      'MEMBER_DISPUTE_OPEN' => (
        'Есть открытые споры',
        leaving ? 'Закройте споры, которые вы открыли, и попробуйте снова.' : 'Участник должен закрыть споры, которые он открыл в этой поездке.',
      ),
      'TRIP_OWNER_REQUIRED' => (
        'Организатор должен остаться',
        'Сервер требует, чтобы организатор оставался участником поездки.',
      ),
      'OWNER_REQUIRED' => (
        'Действие доступно организатору',
        'Исключать участников может только организатор поездки.',
      ),
      _ => (
        leaving
            ? 'Не удалось выйти из поездки'
            : 'Не удалось удалить участника',
        'Попробуйте ещё раз.',
      ),
    };
    final canOpenSettlements = code == 'NONZERO_MEMBER_BALANCE';
    final openSettlements = await _showDialog(
      title: title,
      message: message,
      primary: canOpenSettlements ? 'К взаиморасчётам' : 'Закрыть',
      secondary: canOpenSettlements ? 'Закрыть' : null,
    );
    if (mounted && canOpenSettlements && openSettlements) {
      await _openSettlements();
    }
  }

  Future<bool> _showDialog({
    required String title,
    required String message,
    required String primary,
    String? secondary,
    bool destructive = false,
  }) async =>
      await showDialog<bool>(
        context: context,
        barrierColor: const Color(0x7A12171C),
        builder: (context) => Dialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 26,
            vertical: 24,
          ),
          constraints: const BoxConstraints(maxWidth: 338),
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                Text(title, style: Theme.of(context).textTheme.headlineSmall),
                Text(message, style: Theme.of(context).textTheme.bodySmall),
                FilledButton(
                  style: destructive
                      ? FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFFCE7E5),
                          foregroundColor: const Color(0xFF962D27),
                        )
                      : null,
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(primary),
                ),
                if (secondary != null)
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFEBECEF),
                    ),
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(secondary),
                  ),
              ],
            ),
          ),
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _controller,
    builder: (context, _) {
      final members = _controller.members;
      final busy = _controller.changingMembership;
      final text = Theme.of(context).textTheme;
      final tripName = widget.tripName;
      return PopScope(
        canPop: !busy,
        child: Scaffold(
          appBar: AppBar(
            toolbarHeight: 65,
            backgroundColor: Colors.white,
            scrolledUnderElevation: 0,
            leadingWidth: 58,
            leading: busy ? const SizedBox.shrink() : const BackButton(),
            titleSpacing: 0,
            title: DecoratedBox(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                child: Text('Участники', style: text.headlineSmall),
              ),
            ),
          ),
          body: SafeArea(
            top: false,
            child: members == null && _controller.loading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _refresh,
                    child: FutureBuilder<Map<String, int>>(
                      future: _balances,
                      builder: (context, snapshot) => _buildRoster(
                        members: members,
                        subtitle: members == null
                            ? tripName
                            : '${_memberCount(members.length)} · $tripName',
                        balances: snapshot.data ?? const {},
                        busy: busy,
                      ),
                    ),
                  ),
          ),
        ),
      );
    },
  );

  Widget _buildRoster({
    required List<TripMember>? members,
    required String subtitle,
    required Map<String, int> balances,
    required bool busy,
  }) {
    final candidates = widget.isOrganizer
        ? (members ?? const <TripMember>[])
              .where(
                (member) =>
                    member.role == TripMemberRole.member &&
                    member.userId != widget.currentUserId,
              )
              .toList()
        : const <TripMember>[];
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(17, 0, 17, 30),
          sliver: SliverToBoxAdapter(
            child: Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
          ),
        ),
        if (members != null)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 17),
            sliver: SliverList.separated(
              itemCount: members.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final member = members[index];
                return _MemberRow(
                  key: ValueKey(member.userId),
                  member: member,
                  repository: widget.repository,
                  isCurrentUser: member.userId == widget.currentUserId,
                  balance: balances[member.userId],
                );
              },
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(17, 10, 17, 24),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                if (_controller.loadFailed)
                  TripLoadError(
                    message: 'Не удалось загрузить участников',
                    onRetry: _refresh,
                  ),
                if (members?.isEmpty ?? false)
                  const Text('Пока нет участников'),
                if (busy) const LinearProgressIndicator(),
                if (members != null) ...[
                  if (widget.isOrganizer && widget.onInvite != null)
                    FilledButton(
                      onPressed: busy ? null : widget.onInvite,
                      child: const Text('Пригласить участника'),
                    ),
                  FilledButton(
                    style: secondaryButtonStyle,
                    onPressed: busy ? null : _openSettlements,
                    child: const Text('Посмотреть расчёты'),
                  ),
                  if (candidates.isNotEmpty)
                    FilledButton(
                      style: secondaryButtonStyle,
                      onPressed: busy
                          ? null
                          : () => _selectMemberToRemove(candidates),
                      child: const Text('Удалить участника'),
                    ),
                  if (!widget.isOrganizer)
                    FilledButton(
                      style: secondaryButtonStyle,
                      onPressed: busy ? null : _changeMembership,
                      child: const Text('Выйти из поездки'),
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MemberRow extends StatefulWidget {
  const _MemberRow({
    super.key,
    required this.member,
    required this.repository,
    required this.isCurrentUser,
    this.balance,
  });

  final TripMember member;
  final TripMembersRepository repository;
  final bool isCurrentUser;
  final int? balance;

  @override
  State<_MemberRow> createState() => _MemberRowState();
}

class _MemberRowState extends State<_MemberRow> {
  late Future<Uint8List?>? _avatar = _loadAvatar();

  Future<Uint8List?>? _loadAvatar() => widget.member.avatarPath == null
      ? null
      : widget.repository.getAvatar(widget.member);

  @override
  void didUpdateWidget(_MemberRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.member.avatarPath != widget.member.avatarPath ||
        oldWidget.repository != widget.repository) {
      _avatar = _loadAvatar();
    }
  }

  @override
  Widget build(BuildContext context) {
    final member = widget.member;
    final name = member.name.isEmpty ? 'Участник' : member.name;
    final text = Theme.of(context).textTheme;
    final initials = ColoredBox(
      color: const Color(0xFFEBECEF),
      child: Center(child: Text(name.characters.first.toUpperCase())),
    );
    return TripSurface(
      padding: const EdgeInsets.all(14),
      child: Row(
        spacing: 12,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(13),
            child: SizedBox.square(
              dimension: 40,
              child: FutureBuilder<Uint8List?>(
                future: _avatar,
                builder: (context, snapshot) => snapshot.data == null
                    ? initials
                    : Image.memory(
                        snapshot.data!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => initials,
                        excludeFromSemantics: true,
                      ),
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.isCurrentUser ? '$name (вы)' : name,
                  style: text.labelLarge,
                ),
                Text(
                  member.role == TripMemberRole.owner
                      ? 'Организатор'
                      : 'Участник',
                  style: text.bodySmall,
                ),
              ],
            ),
          ),
          if (widget.balance case final balance?)
            Flexible(
              child: Text(
                '${balance < 0
                    ? '−'
                    : balance > 0
                    ? '+'
                    : ''}'
                '${formatRubleAmount(balance.abs())}\u00a0₽',
                textAlign: TextAlign.end,
                style: text.labelLarge,
              ),
            ),
        ],
      ),
    );
  }
}

String _memberCount(int count) {
  final ending = count % 100;
  if (ending >= 11 && ending <= 14) return '$count человек';
  return count % 10 >= 2 && count % 10 <= 4
      ? '$count человека'
      : '$count человек';
}
