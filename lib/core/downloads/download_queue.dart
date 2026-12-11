/// A long download run, with pause, resume and cancel.
///
/// The queue lives in the database, so it keeps its place if the app closes or
/// is closed on purpose: opening the app again offers to carry on. Each file is
/// saved with one request for the work's page and one for the file, through the
/// shared queue that keeps AO3 to one request at a time, 5 seconds apart.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../db/dao/work_dao.dart';
import '../models/enums.dart';
import '../models/work.dart';
import 'download_models.dart';
import 'download_service.dart';
import 'download_store.dart';

/// Queue stopped because I pressed Cancel.
class _StoppedQueue implements Exception {
  const _StoppedQueue();
}

class DownloadQueue extends ChangeNotifier {
  DownloadQueue({
    required DownloadService service,
    required DownloadStore store,
    required WorkDao workDao,
  })  : _service = service,
        _store = store,
        _workDao = workDao;

  final DownloadService _service;
  final DownloadStore _store;
  final WorkDao _workDao;

  DownloadJob? _job;
  DownloadProgress? _progress;
  bool _running = false;
  bool _paused = false;
  bool _cancelled = false;
  Completer<void>? _resume;

  DownloadJob? get job => _job;
  DownloadProgress? get progress => _progress;
  bool get isRunning => _running;
  bool get isPaused => _paused;

  /// Makes a job for these works and file types. Nothing is downloaded yet.
  Future<int> createJob({
    required List<Work> works,
    required List<DownloadFormat> formats,
    required DownloadSource kind,
    String? folder,
  }) async {
    final List<int> ids = <int>[
      for (final Work work in works)
        if (work.id != null) work.id!,
    ];
    final int jobId = await _store.createJob(
      kind: kind,
      formats: formats,
      folder: folder,
      workIds: ids,
    );
    _job = await _store.job(jobId);
    notifyListeners();
    return jobId;
  }

  /// The job still waiting to finish, if there is one.
  Future<DownloadJob?> openJob() => _store.openJob();

  Future<DownloadJob?> latestJob() => _store.latestJob();

  Future<List<DownloadJobItem>> failures(int jobId) =>
      _store.itemsOf(jobId, state: DownloadItemState.failed);

  /// Runs the job until it is done, paused or cancelled.
  Future<void> start(int jobId) async {
    if (_running) {
      if (_job?.id == jobId) {
        // The same job is already running, for example a second press of
        // "Retry Failed".
        return;
      }
      // One run at a time keeps AO3 to one request at a time. The new job is
      // kept as paused, so it is not lost and has a Resume button.
      await _store.setJobState(jobId, DownloadJobState.paused);
      _progress = const DownloadProgress(
        message: 'Another download is running. Press Resume when it ends.',
      );
      notifyListeners();
      return;
    }
    DownloadJob? job = await _store.job(jobId);
    if (job == null) {
      return;
    }
    _running = true;
    _paused = false;
    _cancelled = false;
    _job = job;
    await _store.setJobState(
      jobId,
      DownloadJobState.running,
      stampStart: job.startedAt == null,
    );
    _progress = DownloadProgress(
      message: 'Starting ${job.kind.label.toLowerCase()}',
      total: job.total,
      isRunning: true,
    );
    notifyListeners();

    try {
      while (true) {
        await _checkpoint();
        final List<DownloadJobItem> batch =
            await _store.queuedItems(jobId, limit: 200);
        if (batch.isEmpty) {
          break;
        }
        for (final DownloadJobItem item in batch) {
          await _checkpoint();
          await _runItem(jobId, item, job.folder);
        }
      }
      job = await _store.refreshJobCounts(jobId);
      final bool anyDone = (job?.done ?? 0) > 0;
      await _store.setJobState(
        jobId,
        anyDone || (job?.failed ?? 0) == 0
            ? DownloadJobState.done
            : DownloadJobState.failed,
        stampFinish: true,
        error: (job?.failed ?? 0) > 0
            ? '${job!.failed} file${job.failed == 1 ? '' : 's'} could not be '
                'saved. Press Retry Failed to try again.'
            : null,
      );
      _progress = DownloadProgress(
        message: _summary(job),
        done: job?.done ?? 0,
        total: job?.total ?? 0,
        failed: job?.failed ?? 0,
        skipped: job?.skipped ?? 0,
        isRunning: false,
      );
    } on _StoppedQueue {
      if (_paused) {
        await _store.setJobState(jobId, DownloadJobState.paused);
        _progress = DownloadProgress(
          message: 'Paused. Press Resume to carry on.',
          done: _job?.done ?? 0,
          total: _job?.total ?? 0,
          failed: _job?.failed ?? 0,
          skipped: _job?.skipped ?? 0,
          isPaused: true,
        );
      } else {
        // The waiting items stay queued on purpose: "Carry on where it stopped"
        // must be able to pick them up.
        await _store.setJobState(
          jobId,
          DownloadJobState.cancelled,
          stampFinish: true,
          error: 'Cancelled. The files already saved were kept.',
        );
        _progress = DownloadProgress(
          message: 'Cancelled. Files already saved were kept.',
          done: _job?.done ?? 0,
          total: _job?.total ?? 0,
          failed: _job?.failed ?? 0,
          skipped: _job?.skipped ?? 0,
        );
      }
    } on Object catch (error) {
      await _store.closeLeftovers(jobId);
      await _store.setJobState(
        jobId,
        DownloadJobState.failed,
        stampFinish: true,
        error: '$error',
      );
      _progress = DownloadProgress(message: 'The queue stopped: $error');
    } finally {
      _running = false;
      _paused = false;
      _cancelled = false;
      _resume = null;
      _job = await _store.job(jobId) ?? _job;
      notifyListeners();
    }
  }

  /// Saves one file and records how it went.
  Future<void> _runItem(int jobId, DownloadJobItem item, String? folder) async {
    final Work? work = await _workDao.findById(item.workId);
    if (work == null) {
      await _store.setItemState(
        item.id!,
        DownloadItemState.failed,
        error: 'This work is no longer in the library.',
      );
      await _refresh(jobId, item, 'The work is gone');
      return;
    }
    _progress = DownloadProgress(
      message: 'Saving ${work.title} (${item.format.label})',
      done: _job?.done ?? 0,
      total: _job?.total ?? 0,
      failed: _job?.failed ?? 0,
      skipped: _job?.skipped ?? 0,
      isRunning: true,
    );
    notifyListeners();

    final DownloadResult result = await _service.downloadOne(
      work,
      item.format,
      folder: folder,
      skipCurrent: _service.settings.skipCurrent,
      reason: _job?.kind ?? DownloadSource.mass,
    );

    if (result.skipped) {
      await _store.setItemState(
        item.id!,
        DownloadItemState.skipped,
        filePath: result.record?.filePath,
        error: 'Already up to date',
      );
    } else if (result.ok) {
      await _store.setItemState(
        item.id!,
        DownloadItemState.done,
        filePath: result.record?.filePath,
      );
    } else {
      await _store.setItemState(
        item.id!,
        DownloadItemState.failed,
        error: result.error,
      );
    }
    await _refresh(jobId, item, work.title);
  }

  Future<void> _refresh(int jobId, DownloadJobItem item, String title) async {
    _job = await _store.refreshJobCounts(jobId);
    _progress = DownloadProgress(
      message: 'Saved ${_job?.done ?? 0} of ${_job?.total ?? 0}: $title',
      done: _job?.done ?? 0,
      total: _job?.total ?? 0,
      failed: _job?.failed ?? 0,
      skipped: _job?.skipped ?? 0,
      isRunning: true,
    );
    notifyListeners();
  }

  String _summary(DownloadJob? job) {
    if (job == null) {
      return 'Done.';
    }
    final List<String> parts = <String>[
      if (job.done > 0) '${job.done} saved',
      if (job.skipped > 0) '${job.skipped} already up to date',
      if (job.failed > 0) '${job.failed} failed',
    ];
    if (parts.isEmpty) {
      return 'Nothing to do.';
    }
    return 'Finished: ${parts.join(', ')}.';
  }

  void pause() {
    if (!_running || _paused) {
      return;
    }
    _paused = true;
    notifyListeners();
  }

  void resume() {
    if (!_paused) {
      return;
    }
    _paused = false;
    final Completer<void>? waiter = _resume;
    _resume = null;
    if (waiter != null && !waiter.isCompleted) {
      waiter.complete();
    }
    notifyListeners();
  }

  void cancel() {
    if (!_running) {
      return;
    }
    _cancelled = true;
    _paused = false;
    final Completer<void>? waiter = _resume;
    _resume = null;
    if (waiter != null && !waiter.isCompleted) {
      waiter.complete();
    }
  }

  /// Puts failed items back in the queue and runs the job again.
  Future<void> retryFailed(int jobId) async {
    final int changed = await _store.requeueFailed(jobId);
    if (changed == 0) {
      return;
    }
    _job = await _store.job(jobId);
    await start(jobId);
  }

  Future<void> _checkpoint() async {
    while (_paused && !_cancelled) {
      _resume ??= Completer<void>();
      await _resume!.future;
    }
    if (_cancelled) {
      throw const _StoppedQueue();
    }
  }
}
