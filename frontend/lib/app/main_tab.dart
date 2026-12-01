import 'package:flutter/material.dart';

enum MainTab {
  home('Главная', 'home'),
  trips('Поездки', 'trips'),
  expenses('Расходы', 'expenses'),
  debts('Долги', 'debts'),
  history('История', 'history', title: 'История погашений');

  const MainTab(this.label, this.asset, {String? title})
    : title = title ?? label;

  final String label;
  final String asset;
  final String title;
}

class MainNavigation extends StatelessWidget {
  const MainNavigation({super.key, required this.tab, required this.onSelect});

  final MainTab tab;
  final ValueChanged<MainTab> onSelect;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    child: DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFFF1F1F1))),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            for (final destination in MainTab.values)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: tab == destination,
                  child: InkWell(
                    onTap: () => onSelect(destination),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 64),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          NavigationImage(
                            tab == destination
                                ? '${destination.asset}_selected'
                                : destination.asset,
                            size: 24,
                          ),
                          Text(
                            destination.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: tab == destination
                                  ? const Color(0xFF2467C7)
                                  : const Color(0xFF686F79),
                              fontWeight: tab == destination
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class NavigationImage extends StatelessWidget {
  const NavigationImage(this.name, {super.key, required this.size});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/main_navigation/$name.png',
    width: size,
    height: size,
    excludeFromSemantics: true,
  );
}
