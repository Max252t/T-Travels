import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

class InvitationQrCode extends StatelessWidget {
  const InvitationQrCode({super.key, required this.code, required this.size});

  final String code;
  final double size;

  @override
  Widget build(BuildContext context) => QrImageView(
    data: code,
    size: size,
    // At least four quiet modules even for a 21×21 QR code.
    padding: EdgeInsets.all(size * 0.14),
    backgroundColor: Colors.white,
    semanticsLabel: 'QR-код приглашения',
  );
}
