/// Vouchers tab — visual "My Vouchers" screen with demo coupons.
///
/// Fully static: coupons cannot be redeemed or shared from the preview.
library;

import 'package:flutter/material.dart';

import 'theme.dart';

/// One demo voucher.
class _DemoVoucher {
  const _DemoVoucher({
    required this.code,
    required this.title,
    required this.subtitle,
    required this.expiry,
    required this.tint,
  });

  final String code;
  final String title;
  final String subtitle;
  final String expiry;
  final Color tint;
}

const List<_DemoVoucher> _vouchers = [
  _DemoVoucher(
    code: 'SNAPP20',
    title: '۲۰٪ تخفیف تا ۵۰٬۰۰۰ تومان',
    subtitle: 'سفر در تهران · حداکثر ۳ بار',
    expiry: '۱۲ روز دیگر منقضی می‌شود',
    tint: SnappColors.green,
  ),
  _DemoVoucher(
    code: 'FOODFRIDAY',
    title: '۳۵٬۰۰۰ تومان تخفیف سفارش غذا',
    subtitle: 'اسنپ فود · فقط جمعه‌ها',
    expiry: '۵ روز دیگر منقضی می‌شود',
    tint: SnappColors.coral,
  ),
  _DemoVoucher(
    code: 'MARKET10',
    title: '۱۰٪ تخفیف سبد سوپرمارکت',
    subtitle: 'سوپرمارکت · بالای ۳۰۰٬۰۰۰ تومان',
    expiry: '۲۱ روز دیگر منقضی می‌شود',
    tint: SnappColors.violet,
  ),
  _DemoVoucher(
    code: 'GOLDBOX',
    title: 'ارسال رایگان اسنپ باکس',
    subtitle: 'داخل تهران · ۲ بار باقی‌مانده',
    expiry: '۳۰ روز دیگر منقضی می‌شود',
    tint: SnappColors.sky,
  ),
];

/// The Vouchers tab view.
class VouchersScreen extends StatelessWidget {
  const VouchersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        key: const Key('vouchers-screen'),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
        children: [
          const Text(
            'تخفیف‌های من',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
              color: SnappColors.ink,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'تخفیف‌هایی که منتظر استفاده‌اند.',
            style: TextStyle(fontSize: 12.5, color: SnappColors.inkSoft),
          ),
          const SizedBox(height: 18),
          for (final voucher in _vouchers) ...[
            _VoucherCard(voucher: voucher),
            const SizedBox(height: 12),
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
                  Icons.local_offer_rounded,
                  size: 20,
                  color: SnappColors.green,
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'پیش‌نمایش — تخفیف‌ها نمایشی‌اند و اینجا '
                    'قابل استفاده نیستند.',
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

/// Coupon card with the dashed tear line of the real voucher design.
class _VoucherCard extends StatelessWidget {
  const _VoucherCard({required this.voucher});

  final _DemoVoucher voucher;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: SnappColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: SnappColors.line),
      ),
      // IntrinsicHeight lets the code stub's Expanded see the row's
      // height — inside a ListView the row itself is unbounded.
      child: IntrinsicHeight(
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      voucher.title,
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
                      voucher.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: SnappColors.inkSoft,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      voucher.expiry,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: voucher.tint,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Perforated edge + code stub.
            SizedBox(
              width: 96,
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  CustomPaint(
                    size: const Size(96, 1),
                    painter: _PerforationPainter(),
                  ),
                  Expanded(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.confirmation_number_rounded,
                            size: 18,
                            color: voucher.tint,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            voucher.code,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                              color: voucher.tint,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dashed divider suggesting the tear-off stub.
class _PerforationPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = SnappColors.line
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    const dash = 4.0;
    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(Offset(x, 0), Offset(x + dash, 0), paint);
      x += dash * 2;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
