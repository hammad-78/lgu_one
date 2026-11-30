import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lgu_one/portal/portal_notifications.dart';
import 'package:lgu_one/theme.dart';
import 'package:lgu_one/utils/web_layout.dart';

/// One section of a portal: a sidebar entry and the screen it opens.
class PortalDestination {
  final IconData icon;
  final String label;
  final WidgetBuilder builder;

  /// Optional count shown next to the label (e.g. items waiting for
  /// review). Called each time the badge is shown, since the drawer is
  /// rebuilt whenever it opens.
  final Stream<int> Function()? badge;

  const PortalDestination({
    required this.icon,
    required this.label,
    required this.builder,
    this.badge,
  });
}

/// Lets screens inside a [PortalShell] open the drawer (narrow windows) or
/// switch section.
class PortalScope extends InheritedWidget {
  /// Opens the navigation drawer; null on wide windows, where the sidebar is
  /// always visible.
  final VoidCallback? openMenu;
  final ValueChanged<int> select;

  const PortalScope({
    super.key,
    required this.openMenu,
    required this.select,
    required super.child,
  });

  static PortalScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PortalScope>();

  @override
  bool updateShouldNotify(PortalScope old) =>
      (old.openMenu == null) != (openMenu == null);
}

/// Which section (index into [PortalShell.destinations]) a screen is in.
class _SectionScope extends InheritedWidget {
  final int index;
  const _SectionScope({required this.index, required super.child});

  @override
  bool updateShouldNotify(_SectionScope old) => old.index != index;
}

/// The leading button a section's root screen puts in its AppBar. On phone
/// widths the first section (Overview) gets the menu button and every other
/// section a back arrow to Overview. Returns null outside a portal and on
/// wide windows (the sidebar is always visible there), so the AppBar keeps
/// its usual behaviour.
Widget? portalMenuButton(BuildContext context) {
  final scope = PortalScope.maybeOf(context);
  final openMenu = scope?.openMenu;
  if (scope == null || openMenu == null) return null;
  final section =
      context.dependOnInheritedWidgetOfExactType<_SectionScope>()?.index ?? 0;
  if (section != 0) {
    return BackButton(onPressed: () => scope.select(0));
  }
  return IconButton(
    tooltip: 'Menu',
    icon: const Icon(Icons.menu),
    onPressed: openMenu,
  );
}

/// Responsive portal frame: a fixed sidebar on wide windows and a drawer on
/// phone widths. Each section keeps its own navigation stack, so screens a
/// section opens stay inside the content area.
class PortalShell extends StatefulWidget {
  final String title;
  final String userName;
  final String userEmail;
  final List<PortalDestination> destinations;
  final Future<void> Function() onSignOut;

  /// The section a tapped push alert of this `type` opens, or null to just
  /// show the portal.
  final int? Function(String type)? sectionForAlert;

  const PortalShell({
    super.key,
    required this.title,
    required this.userName,
    required this.userEmail,
    required this.destinations,
    required this.onSignOut,
    this.sectionForAlert,
  });

  @override
  State<PortalShell> createState() => _PortalShellState();
}

class _PortalShellState extends State<PortalShell> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  late final List<GlobalKey<NavigatorState>> _navigators = List.generate(
    widget.destinations.length,
    (_) => GlobalKey<NavigatorState>(),
  );

  /// Sections are built the first time they are opened, then kept.
  final Set<int> _opened = {0};
  int _index = 0;

  @override
  void initState() {
    super.initState();
    PortalNotifications.openedType.addListener(_openAlert);
    // An alert tapped while the app was closed arrives before the portal.
    WidgetsBinding.instance.addPostFrameCallback((_) => _openAlert());
  }

  @override
  void dispose() {
    PortalNotifications.openedType.removeListener(_openAlert);
    super.dispose();
  }

  void _openAlert() {
    final type = PortalNotifications.openedType.value;
    if (type == null || !mounted) return;
    PortalNotifications.openedType.value = null;
    final section = widget.sectionForAlert?.call(type);
    if (section == null || section >= widget.destinations.length) return;
    // Open the section at its first screen, where new items are listed.
    _navigators[section].currentState?.popUntil((r) => r.isFirst);
    setState(() {
      _index = section;
      _opened.add(section);
    });
  }

  void _select(int index) {
    if (index == _index) {
      // Tapping the open section again goes back to its first screen.
      _navigators[index].currentState?.popUntil((r) => r.isFirst);
    }
    setState(() {
      _index = index;
      _opened.add(index);
    });
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      Navigator.of(context).pop();
    }
  }

  /// The phone's back button / gesture, from the most local step outward:
  /// close the drawer, go back inside the open section, return to the first
  /// section (Overview), and only then leave the app.
  void _handleBack() {
    final scaffold = _scaffoldKey.currentState;
    if (scaffold?.isDrawerOpen ?? false) {
      scaffold!.closeDrawer();
      return;
    }
    final section = _navigators[_index].currentState;
    if (section != null && section.canPop()) {
      section.pop();
      return;
    }
    if (_index != 0) {
      setState(() => _index = 0);
      return;
    }
    SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWideWeb(context);

    final sections = IndexedStack(
      index: _index,
      children: [
        for (var i = 0; i < widget.destinations.length; i++)
          _opened.contains(i)
              ? _SectionScope(
                  index: i,
                  child: Navigator(
                    key: _navigators[i],
                    onGenerateRoute: (_) => MaterialPageRoute(
                      builder: widget.destinations[i].builder,
                    ),
                  ),
                )
              : const SizedBox.shrink(),
      ],
    );

    // A section's navigator reports "can't handle back" whenever its own
    // stack is at its first screen, and Flutter forwards that to Android
    // past this shell's PopScope, so Android would close the app. The shell
    // always handles back (see _handleBack), so report that instead.
    final content = NotificationListener<NavigationNotification>(
      onNotification: (notification) {
        if (notification.canHandlePop) return false;
        const NavigationNotification(canHandlePop: true).dispatch(context);
        return true;
      },
      child: sections,
    );

    final sidebar = _Sidebar(
      title: widget.title,
      userName: widget.userName,
      userEmail: widget.userEmail,
      destinations: widget.destinations,
      selected: _index,
      onSelect: _select,
      onSignOut: widget.onSignOut,
    );

    return PopScope(
      // Back is handled here, so it never skips past the open section.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: PortalScope(
        openMenu: wide ? null : () => _scaffoldKey.currentState?.openDrawer(),
        select: _select,
        child: Scaffold(
          key: _scaffoldKey,
          drawer: wide ? null : Drawer(child: sidebar),
          body: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: 256, child: Material(child: sidebar)),
                    VerticalDivider(
                      width: 1,
                      color: Theme.of(
                        context,
                      ).colorScheme.onSurface.withValues(alpha: 0.1),
                    ),
                    Expanded(child: content),
                  ],
                )
              : content,
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  final String title;
  final String userName;
  final String userEmail;
  final List<PortalDestination> destinations;
  final int selected;
  final ValueChanged<int> onSelect;
  final Future<void> Function() onSignOut;

  const _Sidebar({
    required this.title,
    required this.userName,
    required this.userEmail,
    required this.destinations,
    required this.selected,
    required this.onSelect,
    required this.onSignOut,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final themeController = ThemeController.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
            child: Row(
              children: [
                Icon(Icons.admin_panel_settings, color: primary, size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'LGU Connect',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        title,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 16),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (var i = 0; i < destinations.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: ListTile(
                      dense: true,
                      selected: i == selected,
                      selectedColor: primary,
                      selectedTileColor: primary.withValues(alpha: 0.1),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      leading: Icon(destinations[i].icon, size: 22),
                      title: Text(
                        destinations[i].label,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      trailing: destinations[i].badge == null
                          ? null
                          : _Badge(stream: destinations[i].badge!),
                      onTap: () => onSelect(i),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: CircleAvatar(
              radius: 16,
              backgroundColor: primary,
              child: Text(
                userName.isEmpty ? '?' : userName.trim()[0].toUpperCase(),
                style: TextStyle(
                  color: theme.colorScheme.onPrimary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            title: Text(
              userName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              userEmail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: IconButton(
              tooltip: isDark ? 'Light mode' : 'Dark mode',
              icon: Icon(isDark ? Icons.light_mode : Icons.dark_mode),
              onPressed: () => themeController.setThemeMode(
                isDark ? ThemeMode.light : ThemeMode.dark,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: OutlinedButton.icon(
              onPressed: onSignOut,
              icon: const Icon(Icons.logout),
              label: const Text('Sign out'),
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatefulWidget {
  final Stream<int> Function() stream;
  const _Badge({required this.stream});

  @override
  State<_Badge> createState() => _BadgeState();
}

class _BadgeState extends State<_Badge> {
  late final Stream<int> _stream = widget.stream();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<int>(
      stream: _stream,
      builder: (context, snapshot) {
        final count = snapshot.data ?? 0;
        if (count == 0) return const SizedBox.shrink();
        return Container(
          constraints: const BoxConstraints(minWidth: 22),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.red,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '$count',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        );
      },
    );
  }
}
