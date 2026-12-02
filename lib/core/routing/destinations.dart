import 'package:flutter/material.dart';

import '../auth/user_profile.dart';

enum WorkspaceArea {
  overview,
  proceedings,
  myWork,
  recordings,
  transcription,
  editorial,
  review,
  reports,
  archive,
  profile,
}

class StudioDestination {
  const StudioDestination(
    this.area,
    this.path,
    this.label,
    this.icon,
    this.description,
    this.group,
  );
  final WorkspaceArea area;
  final String path;
  final String label;
  final IconData icon;
  final String description;
  final String group;
  bool visible(WorkspaceAccess access) {
    if (!access.user.active) return false;
    return switch (area) {
      WorkspaceArea.overview || WorkspaceArea.profile => true,
      WorkspaceArea.proceedings => access.has('proceedings.view_proceeding'),
      WorkspaceArea.myWork =>
        access.sections.contains('reporter') &&
            access.has('proceedings.view_reporterassignment'),
      WorkspaceArea.recordings => access.hasAll([
        'proceedings.view_proceeding',
        'recordings.view_recording',
      ]),
      WorkspaceArea.transcription =>
        access.hasAll([
              'proceedings.view_proceeding',
              'recordings.view_recording',
            ]) &&
            (access.has('transcription.view_transcriptionjob') ||
                access.has('transcription.view_transcript')),
      WorkspaceArea.editorial =>
        access.has('editorial.view_workingtranscript') ||
            access.has('editorial.view_compiledreport'),
      WorkspaceArea.review =>
        (access.can('review') || access.has('editorial.assign_reviewers')) &&
            access.has('editorial.view_review'),
      WorkspaceArea.reports => access.has('reports.view_reportexport'),
      WorkspaceArea.archive => access.has('reports.access_archive'),
    };
  }
}

const destinations = [
  StudioDestination(
    WorkspaceArea.overview,
    '/overview',
    'Overview',
    Icons.space_dashboard_outlined,
    'Your workspace at a glance.',
    'Workspace',
  ),
  StudioDestination(
    WorkspaceArea.myWork,
    '/my-work',
    'My work',
    Icons.task_alt_outlined,
    'Assignments and reporting contributions.',
    'Workspace',
  ),
  StudioDestination(
    WorkspaceArea.proceedings,
    '/proceedings',
    'Proceedings',
    Icons.account_balance_outlined,
    'Sittings, meetings and parliamentary context.',
    'Reporting',
  ),
  StudioDestination(
    WorkspaceArea.recordings,
    '/recordings',
    'Recordings',
    Icons.graphic_eq_rounded,
    'Private audio and recording preparation.',
    'Reporting',
  ),
  StudioDestination(
    WorkspaceArea.transcription,
    '/transcription',
    'Transcription',
    Icons.subtitles_outlined,
    'Transcription jobs and source transcripts.',
    'Reporting',
  ),
  StudioDestination(
    WorkspaceArea.editorial,
    '/editorial',
    'Editorial workspace',
    Icons.edit_note_rounded,
    'Working transcripts and report compilation.',
    'Editorial',
  ),
  StudioDestination(
    WorkspaceArea.review,
    '/review',
    'Review',
    Icons.fact_check_outlined,
    'Independent review and required corrections.',
    'Editorial',
  ),
  StudioDestination(
    WorkspaceArea.reports,
    '/reports',
    'Reports',
    Icons.description_outlined,
    'Document exports and report production.',
    'Publishing',
  ),
  StudioDestination(
    WorkspaceArea.archive,
    '/archive',
    'Archive',
    Icons.inventory_2_outlined,
    'Authorized documents and published reports.',
    'Publishing',
  ),
  StudioDestination(
    WorkspaceArea.profile,
    '/profile',
    'Profile & settings',
    Icons.person_outline_rounded,
    'Your account, security and preferences.',
    'Account',
  ),
];
List<StudioDestination> availableDestinations(WorkspaceAccess access) =>
    destinations.where((item) => item.visible(access)).toList(growable: false);
