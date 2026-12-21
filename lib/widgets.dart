import 'package:flutter/material.dart';

import 'theme.dart';

/// Komponen bersama ngikut Music: satu EmptyState + satu row
/// buat Queue/History/Home, panel seragam.
Widget framePanel(T t, Widget child) => Container(
      padding: const EdgeInsets.all(kPagePad),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(kCardRadius),
        border: Border.all(color: t.barBorder),
      ),
      child: child,
    );

class FrameEmptyState extends StatelessWidget {
  final T t;
  final String message;
  const FrameEmptyState(this.t, this.message, {super.key});

  @override
  Widget build(BuildContext context) => framePanel(
        t,
        Text(message, style: ts(t, 12.5, color: t.muted)),
      );
}

/// Shell row daftar: thumbnail 92x52 radius kecil + isi fleksibel.
class FrameListRow extends StatelessWidget {
  final T t;
  final Widget thumb;
  final List<Widget> children;
  const FrameListRow(this.t,
      {super.key, required this.thumb, required this.children});

  @override
  Widget build(BuildContext context) => framePanel(
        t,
        Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(kSmallRadius),
            child: SizedBox(width: 92, height: 52, child: thumb),
          ),
          const SizedBox(width: 14),
          ...children,
        ]),
      );
}
