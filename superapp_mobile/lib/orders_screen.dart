/// Orders tab — visual list of demo rides, food, market and box orders.
///
/// Rows are static demo data; nothing is fetched and no row is tappable.
library;

import 'package:flutter/material.dart';

import 'theme.dart';

/// One demo order entry.
class _DemoOrder {
  const _DemoOrder({
    required this.icon,
    required this.tint,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.status,
  });

  final IconData icon;
  final Color tint;
  final String title;
  final String subtitle;
  final String amount;
  final String status;
}

const List<_DemoOrder> _orders = [
  _DemoOrder(
    icon: Icons.local_taxi_rounded,
    tint: SnappColors.green,
    title: 'سفر به تجریش',
    subtitle: 'برج آزادی ← تجریش · امروز، ۰۸:۱۲',
    amount: '۱۸۵٬۰۰۰ ت',
    status: 'انجام شد',
  ),
  _DemoOrder(
    icon: Icons.restaurant_rounded,
    tint: SnappColors.coral,
    title: 'اسنپ فود · پیتزا ناپولی',
    subtitle: 'تحویل در خیابان ولی‌عصر · دیروز، ۲۱:۴۰',
    amount: '۴۲۰٬۰۰۰ ت',
    status: 'تحویل شد',
  ),
  _DemoOrder(
    icon: Icons.shopping_basket_rounded,
    tint: SnappColors.violet,
    title: 'سوپرمارکت · خرید هفتگی',
    subtitle: 'تحویل در خیابان ولی‌عصر · ۳۰ آذر، ۱۸:۰۵',
    amount: '۱٬۱۵۰٬۰۰۰ ت',
    status: 'تحویل شد',
  ),
  _DemoOrder(
    icon: Icons.local_shipping_rounded,
    tint: SnappColors.sky,
    title: 'اسنپ باکس · بسته به ونک',
    subtitle: 'تحویل شد · ۲۸ آذر، ۱۲:۳۰',
    amount: '۹۵٬۰۰۰ ت',
    status: 'تحویل شد',
  ),
];

/// The Orders tab view.
class OrdersScreen extends StatelessWidget {
  const OrdersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        key: const Key('orders-screen'),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
        children: [
          const Text(
            'سفارش‌ها',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
              color: SnappColors.ink,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'همه سفارش‌ها و درخواست‌های سرویس‌های اسنپ.',
            style: TextStyle(fontSize: 12.5, color: SnappColors.inkSoft),
          ),
          const SizedBox(height: 18),
          const Row(
            children: [
              _FilterChip(label: 'همه', selected: true),
              SizedBox(width: 8),
              _FilterChip(label: 'سفر'),
              SizedBox(width: 8),
              _FilterChip(label: 'غذا'),
              SizedBox(width: 8),
              _FilterChip(label: 'سوپرمارکت'),
            ],
          ),
          const SizedBox(height: 18),
          for (final order in _orders) ...[
            _OrderCard(order: order),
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
                Icon(Icons.inbox_rounded, size: 20, color: SnappColors.green),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'رسیدها و فاکتورهای قدیمی‌تر در اپلیکیشن کامل اسنپ است.',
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

/// Static filter chip.
class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, this.selected = false});

  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: selected ? SnappColors.green : SnappColors.surface,
        borderRadius: BorderRadius.circular(100),
        border: Border.all(
          color: selected ? SnappColors.green : SnappColors.line,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: selected ? Colors.white : SnappColors.inkSoft,
        ),
      ),
    );
  }
}

/// One order row.
class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order});

  final _DemoOrder order;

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
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: order.tint.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(order.icon, size: 22, color: order.tint),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  order.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: SnappColors.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  order.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: SnappColors.inkSoft,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                order.amount,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: SnappColors.ink,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: SnappColors.greenSoft,
                  borderRadius: BorderRadius.circular(100),
                ),
                child: Text(
                  order.status,
                  style: const TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: SnappColors.green,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
