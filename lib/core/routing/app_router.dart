import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../auth/auth_controller.dart';
import '../providers.dart';
import '../../features/auth/login_screen.dart';
import '../../features/auth/session_screen.dart';
import '../../features/dashboard/operational_dashboard.dart';
import '../../features/proceedings/proceedings_screens.dart';
import '../../features/recordings/recordings_screens.dart';
import '../../features/transcription/transcription_screens.dart';
import '../../features/search/search_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/editorial/editorial_controller.dart';
import '../../features/editorial/editorial_workspace.dart';
import '../../features/editorial/editor_screen.dart';
import '../../features/editorial/review_screens.dart';
import '../../features/editorial/compilation_screens.dart';
import '../../features/reports/reports_screens.dart';
import '../../features/reports/report_details.dart';
import '../../features/reports/archive_screen.dart';
import '../../features/reports/pdf_screen.dart';
import '../../features/workspace/workspace_screen.dart';
import '../../features/workspace/workspace_shell.dart';
import 'destinations.dart';

bool _safeDestination(String? path) =>
    path != null &&
    (path == '/workspaces' ||
        path == '/search' ||
        path == '/activity' ||
        path == '/uploads' ||
        destinations.any((item) => item.path == path) ||
        RegExp(r'^/(proceedings|recordings|transcripts)/[0-9a-fA-F-]{36}$')
            .hasMatch(path) ||
        RegExp(r'^/transcription/jobs/[0-9a-fA-F-]{36}$').hasMatch(path) ||
        RegExp(r'^/editorial/(working|submissions|compiled)/[0-9a-fA-F-]{36}$')
            .hasMatch(path) ||
        RegExp(r'^/review/[0-9a-fA-F-]{36}$').hasMatch(path));
String? sessionRedirect(SessionState session, Uri uri) {
  final path = uri.path;
  final from = uri.queryParameters['from'];
  final target = _safeDestination(from)
      ? from!
      : _safeDestination(path)
      ? path
      : '/overview';
  if (session.phase == SessionPhase.starting ||
      session.phase == SessionPhase.unavailable) {
    return path == '/session'
        ? null
        : Uri(path: '/session', queryParameters: {'from': target}).toString();
  }
  if (session.phase != SessionPhase.authenticated) {
    return path == '/login'
        ? null
        : Uri(path: '/login', queryParameters: {'from': target}).toString();
  }
  if (path == '/login' || path == '/session' || path == '/') return target;
  final requested = destinations
      .where((item) => item.path == path || path.startsWith('${item.path}/'))
      .firstOrNull;
  if (requested != null && !requested.visible(session.access!)) {
    return '/access-denied';
  }
  if (path.startsWith('/transcripts/') &&
      !session.access!.hasAll([
        'transcription.view_transcript',
        'transcription.view_transcriptsegment',
        'recordings.view_recording',
        'proceedings.view_proceeding',
      ])) {
    return '/access-denied';
  }
  if (path.startsWith('/editorial/working/') &&
      !session.access!.hasAll([
        'editorial.view_workingtranscript',
        'editorial.view_transcriptblock',
        'recordings.view_recording',
        'proceedings.view_proceeding',
      ])) {
    return '/access-denied';
  }
  if (path.startsWith('/reports/documents/') &&
      !session.access!.has('reports.view_reportdocument')) {
    return '/access-denied';
  }
  if (path.endsWith('/preview') &&
      path.startsWith('/reports/documents/') &&
      !session.access!.has('reports.download_document')) {
    return '/access-denied';
  }
  if (path.startsWith('/reports/publications/') &&
      !session.access!.hasAll([
        'reports.view_publication',
        'reports.access_archive',
      ])) {
    return '/access-denied';
  }
  if (path.startsWith('/editorial/submissions/') &&
      !session.access!.hasAll([
        'editorial.view_submission',
        'editorial.view_transcriptrevision',
        'proceedings.view_proceeding',
      ])) {
    return '/access-denied';
  }
  if (path.startsWith('/editorial/compiled/') &&
      !session.access!.hasAll([
        'editorial.view_compiledreport',
        'editorial.view_compiledreportrevision',
        'proceedings.view_proceeding',
      ])) {
    return '/access-denied';
  }
  if (path == '/uploads' &&
      !session.access!.has('recordings.upload_recording')) {
    return '/access-denied';
  }
  if (path.startsWith('/directory/members/') &&
      !session.access!.has('parliament.view_member')) {
    return '/access-denied';
  }
  if (path.startsWith('/directory/committees/') &&
      !session.access!.has('parliament.view_committee')) {
    return '/access-denied';
  }
  return null;
}

final routerProvider = Provider<GoRouter>((ref) {
  final auth = ref.watch(authProvider);
  final router = GoRouter(
    initialLocation: '/overview',
    refreshListenable: auth,
    redirect: (context, state) => sessionRedirect(auth.state, state.uri),
    errorBuilder: (context, state) => const RouteUnavailableScreen(),
    routes: [
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/session', builder: (_, _) => const SessionScreen()),
      ShellRoute(
        builder: (context, state, child) =>
            WorkspaceShell(location: state.uri.path, child: child),
        routes: [
          GoRoute(
            path: '/reports/exports/:id',
            builder: (_, state) =>
                ExportDetailScreen(id: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/reports/documents/:id',
            builder: (_, state) =>
                DocumentDetailScreen(id: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/reports/documents/:id/preview',
            builder: (_, state) =>
                PrivatePdfScreen(id: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/reports/publications/:id',
            builder: (_, state) =>
                PublicationDetailScreen(id: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/reports/publications/:id/preview',
            builder: (_, state) => PrivatePdfScreen(
              id: state.pathParameters['id']!,
              publication: true,
            ),
          ),
          GoRoute(
            path: '/editorial/working/:id',
            builder: (_, state) =>
                TranscriptEditorScreen(id: state.pathParameters['id']!),
            onExit: (context, state) => leaveEditorial(
              context,
              ref
                  .read(editorialSessionProvider)
                  ?.editors[state.pathParameters['id']],
            ),
          ),
          GoRoute(
            path: '/editorial/submissions/:id',
            builder: (_, state) =>
                SubmissionWorkspaceScreen(id: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/editorial/compiled/:id',
            builder: (_, state) =>
                CompiledReportScreen(id: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/review/:id',
            builder: (_, state) =>
                ReviewDetailScreen(id: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/search',
            builder: (_, _) => const GlobalSearchScreen(),
          ),
          GoRoute(path: '/activity', builder: (_, _) => const ActivityScreen()),
          GoRoute(
            path: '/uploads',
            builder: (_, _) => const UploadRecoveryScreen(),
          ),
          GoRoute(
            path: '/proceedings/:id',
            builder: (_, state) => ProceedingDetailScreen(
              id: state.pathParameters['id']!,
              initialTab: state.uri.queryParameters['tab'] ?? 'overview',
            ),
          ),
          GoRoute(
            path: '/recordings/:id',
            builder: (_, state) =>
                RecordingDetailScreen(id: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/transcription/jobs/:id',
            builder: (_, state) =>
                TranscriptionJobScreen(id: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/transcripts/:id',
            builder: (_, state) =>
                TranscriptScreen(id: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/directory/members/:id',
            builder: (_, state) => DirectoryDetailScreen(
              kind: 'members',
              id: state.pathParameters['id']!,
            ),
          ),
          GoRoute(
            path: '/directory/committees/:id',
            builder: (_, state) => DirectoryDetailScreen(
              kind: 'committees',
              id: state.pathParameters['id']!,
            ),
          ),
          GoRoute(
            path: '/workspaces',
            builder: (_, _) => const WorkspaceScreen(),
          ),
          GoRoute(
            path: '/access-denied',
            builder: (_, _) => const AccessDeniedScreen(),
          ),
          for (final destination in destinations)
            GoRoute(
              path: destination.path,
              builder: (context, state) => switch (destination.area) {
                WorkspaceArea.overview => const OperationalDashboard(),
                WorkspaceArea.proceedings => const ProceedingsScreen(),
                WorkspaceArea.myWork => const ProceedingsScreen(
                  mode: 'my-work',
                ),
                WorkspaceArea.recordings => const ProceedingsScreen(
                  mode: 'recordings',
                ),
                WorkspaceArea.transcription => const ProceedingsScreen(
                  mode: 'transcription',
                ),
                WorkspaceArea.profile => const ProfileScreen(),
                WorkspaceArea.editorial => EditorialWorkspaceScreen(
                  proceeding: state.uri.queryParameters['proceeding'],
                  recording: state.uri.queryParameters['recording'],
                  assignment: state.uri.queryParameters['assignment'],
                  initialTab: state.uri.queryParameters['tab'] ?? 'working',
                ),
                WorkspaceArea.review => const ReviewQueueScreen(),
                WorkspaceArea.reports => ReportsWorkspaceScreen(
                  proceeding: state.uri.queryParameters['proceeding'],
                  working: state.uri.queryParameters['working'],
                  initialTab: state.uri.queryParameters['tab'] ?? 'exports',
                ),
                WorkspaceArea.archive => const ArchiveScreen(),
              },
            ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
