import 'package:flutter/material.dart';

import 'insights_screen.dart';
import 'reports_screen.dart';

/// Which sub-tab Analytics is showing, so feedback can name the exact screen.
final analyticsSubTab = ValueNotifier<int>(0);

const analyticsSubTabNames = ['Insights', 'Reports'];

/// One bottom-nav tab for looking back at your money: Insights (charts for
/// the chosen period) and Reports (year-by-year totals and the pivot table)
/// sit side by side as tabs at the top.
class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: analyticsSubTabNames.length, vsync: this, initialIndex: analyticsSubTab.value);

  @override
  void initState() {
    super.initState();
    _tabs.addListener(() => analyticsSubTab.value = _tabs.index);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Analytics'),
        bottom: TabBar(
          controller: _tabs,
          tabs: [for (final name in analyticsSubTabNames) Tab(text: name)],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        // Swiping sideways would fight the pivot table and chip rows, which
        // scroll sideways too, so sub-tabs change only by tapping.
        physics: const NeverScrollableScrollPhysics(),
        children: const [
          // Kept alive so the chosen year and pivot settings in Reports, and
          // the scroll position in each, survive switching back and forth.
          _KeepAlive(child: InsightsScreen()),
          _KeepAlive(child: ReportsScreen()),
        ],
      ),
    );
  }
}

class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});

  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
