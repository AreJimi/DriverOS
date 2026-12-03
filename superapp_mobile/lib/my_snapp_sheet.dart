/// "My Snapp" profile sheet — visual clone of the profile drawer.
///
/// Rows mirror ``my_snapp_static_fallback_*`` resources of the Snapp
/// 308 app (Orders, Snapp Club, Snapp Pro, Support, Invite friends,
/// Messages, Settings, Terms and conditions). All rows are inert
/// previews.
library;

import 'package:flutter/material.dart';

import 'theme.dart';

/// One profile row entry.
class _ProfileRow {
  const _ProfileRow({required this.icon, required this.title});

  final IconData icon;
  final String title;
}

const List<_ProfileRow> _rows = [
  _ProfileRow(icon: Icons.receipt_long_rounded, title: 'Orders'),
  _ProfileRow(icon: Icons.card_giftcard_rounded, title: 'Snapp Club'),
  _ProfileRow(icon: Icons.workspace_premium_rounded, title: 'Snapp Pro'),
  _ProfileRow(icon: Icons.favorite_rounded, title: 'Golden Return'),
  _ProfileRow(icon: Icons.headset_mic_rounded, title: 'Support'),
  _ProfileRow(icon: Icons.currency_exchange_rounded, title: 'Invite friends'),
  _ProfileRow(icon: Icons.chat_bubble_rounded, title: 'Messages'),
  _ProfileRow(icon: Icons.settings_rounded, title: 'Settings'),
  _ProfileRow(icon: Icons.description_rounded, title: 'Terms and conditions'),
];

/// Shows the profile sheet above the current screen.
Future<void> showMySnappSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const MySnappSheet(),
  );
}

/// The sheet itself.
class MySnappSheet extends StatelessWidget {
  const MySnappSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.86,
      ),
      decoration: const BoxDecoration(
        color: SnappColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          key: const Key('my-snapp-sheet'),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 14),
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: SnappColors.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const _ProfileHeader(),
              const SizedBox(height: 16),
              const Row(
                children: [
                  Expanded(
                    child: _WalletTile(label: 'Wallet', value: '245,000 T'),
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: _WalletTile(label: 'Points', value: '1,240 Pts'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              ..._rows.map(
                (row) => _Row(
                  icon: row.icon,
                  title: row.title,
                  onTap: () {
                    Navigator.of(context).pop();
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(content: Text('${row.title} — coming soon')),
                      );
                  },
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Snapp superapp · preview build',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 10.5, color: SnappColors.inkSoft),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}

/// Avatar, name and Pro badge.
class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const CircleAvatar(
          radius: 27,
          backgroundColor: SnappColors.green,
          child: Text(
            'S',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
        ),
        const SizedBox(width: 12),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Sara Rahimi',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: SnappColors.ink,
                ),
              ),
              SizedBox(height: 3),
              Text(
                '+98 912 000 0000 · Gold member',
                style: TextStyle(fontSize: 11.5, color: SnappColors.inkSoft),
              ),
            ],
          ),
        ),
        const _ProBadge(),
      ],
    );
  }
}

/// Gold "Pro" pill.
class _ProBadge extends StatelessWidget {
  const _ProBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: SnappColors.amber.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(100),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.workspace_premium_rounded,
            size: 13,
            color: SnappColors.amber,
          ),
          SizedBox(width: 4),
          Text(
            'PRO',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
              color: SnappColors.amber,
            ),
          ),
        ],
      ),
    );
  }
}

/// Wallet + points summary tiles under the avatar.
class _WalletTile extends StatelessWidget {
  const _WalletTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: SnappColors.canvas,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: SnappColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 10.5, color: SnappColors.inkSoft),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: SnappColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}

/// One inert profile row.
class _Row extends StatelessWidget {
  const _Row({required this.icon, required this.title, required this.onTap});

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Row(
          children: [
            Icon(icon, size: 20, color: SnappColors.green),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: SnappColors.ink,
                ),
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: SnappColors.line,
            ),
          ],
        ),
      ),
    );
  }
}
