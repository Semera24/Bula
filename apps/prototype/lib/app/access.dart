// UI-side access rules for the prototype (QA-001). These only decide what a
// screen shows; the authoritative check is the hub's (packages/hub_core
// authz.dart). Mirrors docs/RBAC_AND_PERMISSION_MATRIX.md. Default deny.
import '../domain/models.dart';

/// Demo build switch. Release builds pass --dart-define=BULA_DEMO=false:
/// no demo launcher, no demo accounts list, no `as=` deep-link sign-in.
const bool kDemoMode = bool.fromEnvironment('BULA_DEMO', defaultValue: true);

/// Routes anyone may open: welcome, sign-in, owner sign-up, staff invite,
/// About, guest web, first-run setup, and (demo builds only) the demo tour.
const Set<String> publicRoutes = {
  '/',
  '/login',
  '/register',
  '/join',
  '/about',
  '/menu',
  '/onboarding',
  '/demo',
};

/// Staff routes and the roles allowed to open them. Anything not listed here
/// and not public is denied.
const Map<String, Set<StaffRole>> routeAccess = {
  // Waiters work their tables; the cashier may view occupancy (RBAC: view all
  // table occupancy) but sees amounts only through the cashier screen.
  '/waiter': {StaffRole.waiter, StaffRole.cashier, StaffRole.owner},
  '/pos': {StaffRole.waiter, StaffRole.owner},
  '/kitchen': {StaffRole.kitchen, StaffRole.owner},
  '/cashier': {StaffRole.cashier, StaffRole.owner},
  // Waiters see only their own tips; the screen filters.
  '/tips': {StaffRole.waiter, StaffRole.cashier, StaffRole.owner},
  // My day: waiters see their own orders; kitchen and owner the café's.
  // The kitchen's list never shows prices; the screen hides them.
  '/today': {StaffRole.waiter, StaffRole.kitchen, StaffRole.owner},
  // Receive supplies: kitchen by delegation (granted in the demo data).
  '/supplies': {StaffRole.kitchen, StaffRole.owner},
  '/owner': {StaffRole.owner},
  '/admin': {StaffRole.owner},
};

/// Where a role lands after sign-in.
String homeFor(StaffRole r) => switch (r) {
  StaffRole.waiter => '/waiter',
  StaffRole.cashier => '/cashier',
  StaffRole.kitchen => '/kitchen',
  StaffRole.owner => '/owner',
};

enum RouteAccess { allowed, needsSignIn, denied }

RouteAccess accessFor(String path, StaffMember? me) {
  if (publicRoutes.contains(path)) {
    return path == '/demo' && !kDemoMode
        ? RouteAccess.denied
        : RouteAccess.allowed;
  }
  final allowed = routeAccess[path];
  if (me == null) return RouteAccess.needsSignIn;
  if (allowed == null || !allowed.contains(me.role)) return RouteAccess.denied;
  return RouteAccess.allowed;
}

/// May [me] see money and order details for [table]? Owner and cashier: yes.
/// Waiter: only tables assigned to them (others show occupancy only).
bool canSeeTableDetails(StaffMember? me, DiningTable table) {
  if (me == null) return false;
  return switch (me.role) {
    StaffRole.owner || StaffRole.cashier => true,
    StaffRole.waiter => table.waiterId == null || table.waiterId == me.id,
    StaffRole.kitchen => false,
  };
}

/// May [me] take orders on [table]? Free tables, or tables assigned to them.
bool canOrderFor(StaffMember? me, DiningTable table) {
  if (me == null) return false;
  return switch (me.role) {
    StaffRole.owner => true,
    StaffRole.waiter => table.waiterId == null || table.waiterId == me.id,
    _ => false,
  };
}
