import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/demo_repository.dart';
import '../data/estates_repository.dart';
import '../screens/shell.dart';
import '../services/push.dart';
import '../state/estates_state.dart';
import '../state/platform_session.dart';

/// What the shell may do about the session itself (not the building):
/// sign out of Firebase, or leave the sample building.
class SessionControls {
  const SessionControls({
    this.signOut,
    this.exitDemo,
    this.forgetBuilding,
    this.switchBuilding,
    this.demoBecause,
  });

  final Future<void> Function()? signOut;
  final VoidCallback? exitDemo;

  /// Why the sample building is open when nobody asked for it — the message
  /// Firebase failed with. Null when the demo was chosen on purpose, which is
  /// the difference the banner has to show: a misconfigured release otherwise
  /// looks exactly like a deliberate demo.
  final String? demoBecause;

  /// Drops the pointer to this building (used after being removed from it),
  /// returning the user to onboarding.
  final Future<void> Function()? forgetBuilding;

  /// Goes back to the picker. Null when this user belongs to only one
  /// building, so the control is hidden rather than shown doing nothing.
  final VoidCallback? switchBuilding;

  static const none = SessionControls();
}

/// One open building: its repository, its live state and the shell.
class BuildingSession extends StatelessWidget {
  const BuildingSession({
    super.key,
    required this.repository,
    this.controls = SessionControls.none,
    this.platform = PlatformSession.none,
  });

  /// The in-memory sample building.
  factory BuildingSession.demo({
    Key? key,
    VoidCallback? onExit,
    String? because,
    PlatformSession platform = PlatformSession.none,
  }) =>
      BuildingSession(
        key: key,
        repository: DemoEstatesRepository(),
        controls: SessionControls(exitDemo: onExit, demoBecause: because),
        platform: platform,
      );

  final EstatesRepository repository;
  final SessionControls controls;

  /// The platform flag. Provided here rather than by each caller, because the
  /// shell asks for it on every build and a session built straight from
  /// `main.dart` — the fallback demo when Firebase will not start — has no
  /// other place to supply it.
  final PlatformSession platform;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<PlatformSession>.value(value: platform),
        Provider<SessionControls>.value(value: controls),
        ChangeNotifierProvider<EstatesState>(
          create: (_) => EstatesState(repository, nudge: _nudge(repository)),
        ),
      ],
      child: const EstatesShell(),
    );
  }

  /// Who to ask when a write needs somebody else to act.
  ///
  /// Null on the sample building — there is nobody to tell and its id is not a
  /// Firestore document — and null in a build that was never given a server
  /// URL, so such a build stays quiet instead of posting to nowhere.
  static Nudge? _nudge(EstatesRepository repo) {
    if (repo.isDemo || !Push.instance.configured) return null;
    return (kind, docId) => Push.instance.nudge(
          buildingId: repo.buildingId,
          kind: kind,
          docId: docId,
        );
  }
}
