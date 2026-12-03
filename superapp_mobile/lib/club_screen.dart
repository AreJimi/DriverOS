/// Snapp Club tab — demo loyalty overview.
///
/// Static tier, points and rewards; no views into the real club.
library;

import 'package:flutter/material.dart';

import 'theme.dart';

/// One demo reward row.
class _ClubReward {
  const _ClubReward({
    required this.icon,
    required this.title,
    required this.cost,
  });

  final IconData icon;
  final String title;
  final String cost;
}

const List<_ClubReward> _rewards = [
  _ClubReward(
    icon: Icons.local_taxi_rounded,
    title: '40,000 T ride credit',
    cost: '800 Pts',
  ),
  _ClubReward(
    icon: Icons.restaurant_rounded,
    title: 'Free delivery week',
    cost: '500 Pts',
  ),
  _ClubReward(
    icon: Icons.local_offer_rounded,
    title: 'Mystery voucher',
    cost: '300 Pts',
  ),
];

/// The Snapp Club tab view.
class ClubScreen extends StatelessWidget {
  const ClubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        key: const Key('club-screen'),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
        children: [
          const Text(
            'Snapp Club',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
              color: SnappColors.ink,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Earn points with every order, spend them on rewards.',
            style: TextStyle(fontSize: 12.5, color: SnappColors.inkSoft),
          ),
          const SizedBox(height: 18),
          const _TierCard(),
          const SizedBox(height: 22),
          const Text(
            'Rewards for you',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: SnappColors.ink,
            ),
          ),
          const SizedBox(height: 12),
          for (final reward in _rewards) ...[
            _RewardRow(reward: reward),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: SnappColors.greenSoft,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Row(
              children: [
                Icon(
                  Icons.emoji_events_rounded,
                  size: 20,
                  color: SnappColors.green,
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Preview — club data is sample content for the demo.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: SnappColors.inkSoft,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Dark tier card with points and progress.
class _TierCard extends StatelessWidget {
  const _TierCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [SnappColors.greenDarkest, Color(0xFF1D4A33)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(100),
                ),
                child: const Text(
                  'GOLD TIER',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: SnappColors.greenStatus,
                  ),
                ),
              ),
              const Spacer(),
              const Icon(
                Icons.workspace_premium_rounded,
                size: 22,
                color: SnappColors.amber,
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            '1,240 Pts',
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: const LinearProgressIndicator(
              value: 0.62,
              minHeight: 6,
              backgroundColor: Color(0x24FFFFFF),
              valueColor: AlwaysStoppedAnimation<Color>(
                SnappColors.greenStatus,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '210 Pts to Platinum',
            style: TextStyle(
              fontSize: 11.5,
              color: Colors.white.withValues(alpha: 0.75),
            ),
          ),
        ],
      ),
    );
  }
}

/// One reward row.
class _RewardRow extends StatelessWidget {
  const _RewardRow({required this.reward});

  final _ClubReward reward;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: SnappColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: SnappColors.line),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: SnappColors.greenSoft,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(reward.icon, size: 21, color: SnappColors.green),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              reward.title,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: SnappColors.ink,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: SnappColors.canvas,
              borderRadius: BorderRadius.circular(100),
              border: Border.all(color: SnappColors.line),
            ),
            child: Text(
              reward.cost,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: SnappColors.green,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
