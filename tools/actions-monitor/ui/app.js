(() => {
  "use strict";

  const LS = {
    autoPull: "rg_monitor_auto_pull",
    sound: "rg_monitor_sound",
    workflow: "rg_monitor_workflow"
  };

  const state = {
    data: null,
    clockOffsetMs: 0,
    selectedRunId: null,
    workflowId: localStorage.getItem(LS.workflow) || "",
    autoPull: localStorage.getItem(LS.autoPull) === "1",
    soundEnabled: localStorage.getItem(LS.sound) !== "0",
    stepsOpen: false,
    isLoading: false,
    isPulling: false,
    firstLoadDone: false,
    sessionStartMs: Date.now(),
    seenRunStatuses: new Map(),
    autoPulledRunIds: new Set(),
    lastLogText: "",
    pollTimer: null,
    pullPollTimer: null,
    tickTimer: null,
    toastTimer: null
  };

  const el = {
    body: document.body,
    workflowSelect: document.getElementById("workflowSelect"),
    liveDot: document.getElementById("liveDot"),
    runnerText: document.getElementById("runnerText"),
    refreshBtn: document.getElementById("refreshBtn"),
    soundBtn: document.getElementById("soundBtn"),
    openGithubBtn: document.getElementById("openGithubBtn"),
    shutdownBtn: document.getElementById("shutdownBtn"),

    heroPercent: document.getElementById("heroPercent"),
    heroRunTag: document.getElementById("heroRunTag"),
    heroCommitHint: document.getElementById("heroCommitHint"),
    heroProgressFill: document.getElementById("heroProgressFill"),
    stepsToggleBtn: document.getElementById("stepsToggleBtn"),
    heroPhaseLine: document.getElementById("heroPhaseLine"),
    stepsCaret: document.getElementById("stepsCaret"),
    heroTriggerMeta: document.getElementById("heroTriggerMeta"),
    stepsDrawer: document.getElementById("stepsDrawer"),
    stepsDrawerList: document.getElementById("stepsDrawerList"),

    taskList: document.getElementById("taskList"),

    ipaStatusPill: document.getElementById("ipaStatusPill"),
    ipaStatusIcon: document.getElementById("ipaStatusIcon"),
    ipaStatusText: document.getElementById("ipaStatusText"),
    pullPrimaryBtn: document.getElementById("pullPrimaryBtn"),
    pullSpinner: document.getElementById("pullSpinner"),
    pullPrimaryLabel: document.getElementById("pullPrimaryLabel"),
    openIpaBtn: document.getElementById("openIpaBtn"),
    viewLogBtn: document.getElementById("viewLogBtn"),
    autoPullBtn: document.getElementById("autoPullBtn"),

    toast: document.getElementById("toast"),
    logModal: document.getElementById("logModal"),
    logModalChip: document.getElementById("logModalChip"),
    logSearchInput: document.getElementById("logSearchInput"),
    closeLogModalBtn: document.getElementById("closeLogModalBtn"),
    logModalContent: document.getElementById("logModalContent")
  };

  function escapeHtml(str) {
    if (str === null || str === undefined) return "";
    return String(str)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }

  function formatClock(seconds) {
    if (seconds === null || seconds === undefined || Number.isNaN(seconds)) return "--:--";
    const s = Math.max(0, Math.round(seconds));
    const h = Math.floor(s / 3600);
    const m = Math.floor((s % 3600) / 60);
    const rem = s % 60;
    if (h > 0) return `${h}:${String(m).padStart(2, "0")}:${String(rem).padStart(2, "0")}`;
    return `${String(m).padStart(2, "0")}:${String(rem).padStart(2, "0")}`;
  }

  function formatShortDur(seconds) {
    if (seconds === null || seconds === undefined || Number.isNaN(seconds)) return "--";
    const s = Math.max(0, Math.round(seconds));
    if (s < 60) return `${s}s`;
    const m = Math.floor(s / 60);
    const rem = s % 60;
    return `${m}m ${String(rem).padStart(2, "0")}s`;
  }

  function formatBytes(bytes) {
    if (!bytes && bytes !== 0) return "--";
    if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
    return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
  }

  function formatRelative(isoStr) {
    if (!isoStr) return "";
    const ts = Date.parse(isoStr);
    if (Number.isNaN(ts)) return "";
    const diff = Math.round((Date.now() + state.clockOffsetMs - ts) / 1000);
    if (diff < 10) return "刚刚";
    if (diff < 60) return `${diff}秒前`;
    const m = Math.floor(diff / 60);
    if (m < 60) return `${m}分钟前`;
    const h = Math.floor(m / 60);
    if (h < 24) return `${h}小时前`;
    return `${Math.floor(h / 24)}天前`;
  }

  function formatShortTime(isoStr) {
    if (!isoStr) return "";
    const d = new Date(isoStr);
    if (Number.isNaN(d.getTime())) return "";
    return `${String(d.getHours()).padStart(2, "0")}:${String(d.getMinutes()).padStart(2, "0")}`;
  }

  function shortVersion(run) {
    if (!run) return "-";
    if (run.versionMarketing) return `v${run.versionMarketing}`;
    if (run.version && run.version !== "-") return run.version.split(" ")[0];
    return "-";
  }

  function statusClass(status, conclusion) {
    if (status === "in_progress") return "running";
    if (status === "queued" || status === "waiting" || status === "requested" || status === "pending") return "queued";
    if (status === "completed") {
      if (conclusion === "success") return "success";
      if (conclusion === "failure") return "failure";
    }
    return "neutral";
  }

  function showToast(msg, kind = "") {
    el.toast.textContent = msg;
    el.toast.className = `toast ${kind}`;
    if (state.toastTimer) clearTimeout(state.toastTimer);
    state.toastTimer = setTimeout(() => el.toast.classList.add("hidden"), 3200);
  }

  function playChime(ok = true) {
    if (!state.soundEnabled) return;
    try {
      const AudioCtx = window.AudioContext || window.webkitAudioContext;
      if (!AudioCtx) return;
      const ctx = new AudioCtx();
      const notes = ok ? [523.25, 659.25, 783.99] : [330, 261.63];
      notes.forEach((freq, i) => {
        const osc = ctx.createOscillator();
        const gain = ctx.createGain();
        osc.type = "sine";
        osc.frequency.value = freq;
        const t = ctx.currentTime + i * 0.1;
        gain.gain.setValueAtTime(0.001, t);
        gain.gain.exponentialRampToValueAtTime(0.07, t + 0.02);
        gain.gain.exponentialRampToValueAtTime(0.0001, t + 0.38);
        osc.connect(gain);
        gain.connect(ctx.destination);
        osc.start(t);
        osc.stop(t + 0.4);
      });
      setTimeout(() => ctx.close().catch(() => {}), 1400);
    } catch {}
  }

  async function notifyDesktop(title, body, icon = "Info") {
    try {
      await fetch("/api/notify", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ title, body, icon })
      });
    } catch {}
    if ("Notification" in window && Notification.permission === "granted") {
      try { new Notification(title, { body }); } catch {}
    }
  }

  async function apiGet(url) {
    const resp = await fetch(url, { cache: "no-store" });
    const data = await resp.json();
    if (!resp.ok) throw new Error(data.error || `HTTP ${resp.status}`);
    return data;
  }

  async function apiPost(url, payload = {}) {
    const resp = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload)
    });
    const data = await resp.json();
    if (!resp.ok) throw new Error(data.error || `HTTP ${resp.status}`);
    return data;
  }

  function syncWorkflowSelect(workflows, activeId, defaultId) {
    if (!Array.isArray(workflows) || workflows.length === 0) return;
    const targetVal = state.workflowId || activeId || defaultId || "";
    const opts = workflows.map(w => ({ value: String(w.id), label: w.name }));
    opts.push({ value: "all", label: "All Workflows" });

    const curSig = Array.from(el.workflowSelect.options).map(o => `${o.value}:${o.text}`).join("|");
    const nextSig = opts.map(o => `${o.value}:${o.label}`).join("|");
    if (curSig !== nextSig) {
      el.workflowSelect.innerHTML = "";
      opts.forEach(o => {
        const op = document.createElement("option");
        op.value = o.value;
        op.textContent = o.label;
        el.workflowSelect.appendChild(op);
      });
    }
    if (targetVal) el.workflowSelect.value = targetVal;
  }

  function checkCompletions(runs, targetWorkflowPath) {
    if (!Array.isArray(runs)) return;
    if (!state.firstLoadDone) {
      runs.forEach(r => state.seenRunStatuses.set(r.id, r.status));
      state.firstLoadDone = true;
      return;
    }

    for (const r of runs) {
      const prev = state.seenRunStatuses.get(r.id);
      state.seenRunStatuses.set(r.id, r.status);
      const finished =
        (prev && prev !== "completed" && r.status === "completed") ||
        (!prev && r.status === "completed" && Date.parse(r.updatedAt) > state.sessionStartMs - 8000);

      if (finished) {
        const ok = r.conclusion === "success";
        const isUnsigned = r.path === targetWorkflowPath || r.name === "Unsigned IPA";
        const title = ok ? `Run #${r.runNumber} 构建成功` : `Run #${r.runNumber} 结束 (${r.conclusion || r.status})`;
        const body = `${shortVersion(r)} · ${r.shortSha} ${r.commitTitle}`;
        playChime(ok);
        notifyDesktop(title, body, ok ? "Info" : "Warning");
        showToast(`${title} · ${shortVersion(r)}`, ok ? "ok" : "err");

        if (ok && isUnsigned && state.autoPull && !state.autoPulledRunIds.has(r.id)) {
          state.autoPulledRunIds.add(r.id);
          triggerPull(r);
        }
      }
    }
  }

  function renderProgress(run) {
    if (!run) {
      el.heroPercent.textContent = "--%";
      el.heroRunTag.textContent = "暂无构建记录";
      el.heroCommitHint.textContent = "";
      el.heroPhaseLine.textContent = "等待 GitHub Actions 触发";
      el.heroTriggerMeta.textContent = "";
      el.heroProgressFill.style.width = "0%";
      return;
    }

    const cls = statusClass(run.status, run.conclusion);
    el.body.setAttribute("data-theme-status", cls === "running" ? "in_progress" : cls);
    el.liveDot.className = `live-dot ${cls}`;

    const job0 = run.jobs && run.jobs.length > 0 ? run.jobs[0] : null;
    const runner = job0 && job0.labels && job0.labels.length > 0 ? job0.labels[0] : "macos-26";
    el.runnerText.textContent = runner;

    el.heroRunTag.textContent = `Run #${run.runNumber} · ${shortVersion(run)}`;
    el.heroCommitHint.textContent = run.commitTitle || "";
    el.heroCommitHint.title = `${run.shortSha} · ${run.commitTitle || ""}`;
    el.heroTriggerMeta.textContent = `${formatRelative(run.createdAt)} · ${formatShortTime(run.createdAt)}`;

    updateLiveNumbers(run);
    renderStepsDrawer(run);
  }

  function updateLiveNumbers(run) {
    if (!run || !run.progress) return;
    const p = run.progress;
    const nowServerMs = Date.now() + state.clockOffsetMs;

    let elapsed = p.elapsedSeconds || 0;
    if (run.isActive && run.runStartedAt) {
      const sMs = Date.parse(run.runStartedAt);
      if (!Number.isNaN(sMs)) elapsed = Math.max(0, (nowServerMs - sMs) / 1000);
    }

    let pct = p.percent || 0;
    if (run.status === "in_progress" && p.estimatedTotalSeconds > 0) {
      const pollDelta = Math.max(0, elapsed - (p.elapsedSeconds || 0));
      pct = Math.min(99, Math.max(pct, Math.round(((pct / 100) * p.estimatedTotalSeconds + pollDelta) / p.estimatedTotalSeconds * 100)));
    }

    el.heroPercent.textContent = `${pct}%`;
    const cls = statusClass(run.status, run.conclusion);
    el.heroProgressFill.className = `progress-fill ${cls}`;
    el.heroProgressFill.style.width = `${pct}%`;

    if (run.status === "in_progress") {
      const phaseShort = (p.phaseLabel || "Running").replace(/\s*\(.*?\)\s*/g, "").trim();
      el.heroPhaseLine.textContent = `${phaseShort} · ${formatClock(elapsed)} / ~${formatClock(p.estimatedTotalSeconds)}`;
    } else if (run.status === "queued" || run.status === "waiting" || run.status === "pending") {
      el.heroPhaseLine.textContent = `排队等待 Runner · ${formatClock(elapsed)}`;
    } else if (run.conclusion === "success") {
      el.heroPhaseLine.textContent = `构建完成 · ${formatClock(elapsed)} · ${run.shortSha} (${p.completedSteps || 0}/${p.totalSteps || 0} Steps)`;
    } else {
      el.heroPhaseLine.textContent = `构建结束 (${run.conclusion || run.status}) · ${formatClock(elapsed)}`;
    }
  }

  function renderStepsDrawer(run) {
    if (!state.stepsOpen) return;
    const job = run && run.jobs && run.jobs.length > 0 ? run.jobs[0] : null;
    if (!job || !Array.isArray(job.steps) || job.steps.length === 0) {
      el.stepsDrawerList.innerHTML = '<div class="task-empty" style="padding:10px">暂无步骤明细</div>';
      return;
    }

    const nowServerMs = Date.now() + state.clockOffsetMs;
    el.stepsDrawerList.innerHTML = job.steps.map(s => {
      let stCls = s.status;
      let dotCls = s.status;
      if (s.status === "completed") {
        dotCls = s.conclusion === "success" ? "success" : (s.conclusion === "skipped" ? "skipped" : "failure");
      }
      let dur = s.durationSeconds;
      if (s.status === "in_progress" && s.startedAt) {
        const ms = Date.parse(s.startedAt);
        if (!Number.isNaN(ms)) dur = Math.max(0, (nowServerMs - ms) / 1000);
      }
      const timeStr = s.status === "completed"
        ? formatShortDur(dur)
        : (s.status === "in_progress"
          ? `${formatShortDur(dur)} / ~${formatShortDur(s.expectedDurationSeconds)}`
          : `~${formatShortDur(s.expectedDurationSeconds)}`);
      return `
        <div class="mini-step-row ${stCls}">
          <span class="mini-step-dot ${dotCls}"></span>
          <span class="mini-step-name" title="${escapeHtml(s.name)}">${escapeHtml(s.name)}</span>
          <span class="mini-step-time">${escapeHtml(timeStr)}</span>
        </div>
      `;
    }).join("");
  }

  function renderTaskList(runs, selectedId) {
    if (!Array.isArray(runs) || runs.length === 0) {
      el.taskList.innerHTML = '<div class="task-empty">当前工作流下暂无构建记录</div>';
      return;
    }

    const nowServerMs = Date.now() + state.clockOffsetMs;
    el.taskList.innerHTML = runs.slice(0, 12).map(r => {
      const cls = statusClass(r.status, r.conclusion);
      const isSelected = selectedId && r.id === selectedId;
      let dur = r.durationSeconds;
      if (r.isActive && r.runStartedAt) {
        const sMs = Date.parse(r.runStartedAt);
        if (!Number.isNaN(sMs)) dur = Math.max(0, (nowServerMs - sMs) / 1000);
      }

      let chipHtml = "";
      if (r.isActive) {
        chipHtml = `<span class="task-chip running">${r.status === "in_progress" ? "Running" : "Queued"}</span>`;
      } else if (r.isSyncedToIpa) {
        chipHtml = `<button class="task-chip synced" type="button" data-pull-run="${r.id}" title="已同步到 _ipa（点击重新拉取）">Synced</button>`;
      } else {
        chipHtml = `<button class="task-chip pullable" type="button" data-pull-run="${r.id}" ${state.isPulling ? "disabled" : ""} title="拉取此 Run 产物到 _ipa">Pull</button>`;
      }

      return `
        <div class="task-row ${isSelected ? "selected" : ""}" data-run-id="${r.id}" title="${escapeHtml(r.commitTitle)}">
          <div class="task-left">
            <span class="task-dot ${cls}"></span>
            <span class="task-run-num">#${r.runNumber}</span>
            <span class="task-ver">${escapeHtml(shortVersion(r))}</span>
            <span class="task-sha">${escapeHtml(r.shortSha)}</span>
            <span class="task-dur">${formatClock(dur)}</span>
            <span class="task-msg">${escapeHtml(r.commitTitle)}</span>
          </div>
          ${chipHtml}
        </div>
      `;
    }).join("");
  }

  function getPrimaryPullTarget(data) {
    if (!data) return null;
    const sel = data.selectedRun;
    if (sel && sel.status === "completed") return sel;
    if (Array.isArray(data.runs)) {
      return data.runs.find(r => r.status === "completed" && r.conclusion === "success")
        || data.runs.find(r => r.status === "completed")
        || null;
    }
    return null;
  }

  function renderFooter(data) {
    if (!data) return;
    const ipa = data.ipaStatus;
    const pull = data.pullState;

    el.ipaStatusPill.className = "ipa-status-pill";
    if (state.isPulling && pull && pull.status === "running") {
      el.ipaStatusPill.classList.add("pulling");
      el.ipaStatusIcon.textContent = "↻";
      el.ipaStatusText.textContent = pull.message || "正在拉取...";
    } else if (ipa && ipa.files && ipa.files.archiveLog && ipa.files.archiveLog.exists) {
      const log = ipa.files.archiveLog;
      const full = ipa.files.fullIpa;
      const appOnly = ipa.files.appOnlyIpa;
      const tipParts = [
        ipa.syncMeta && ipa.syncMeta.runNumber ? `Run #${ipa.syncMeta.runNumber} (${ipa.syncMeta.version || "-"})` : "本地 _ipa",
        `Full: ${full && full.exists ? formatBytes(full.sizeBytes) : "缺失"}`,
        `AppOnly: ${appOnly && appOnly.exists ? formatBytes(appOnly.sizeBytes) : "缺失"}`,
        `Log: ${log.lineCount} 行`
      ];
      el.ipaStatusPill.title = tipParts.join(" · ");

      if (log.archiveSucceeded) {
        el.ipaStatusPill.classList.add("ok");
        el.ipaStatusIcon.textContent = "✓";
        const suffix = ipa.hasNewerRemoteSuccess ? "有新版本可拉取" : "_ipa Ready";
        el.ipaStatusText.textContent = `ARCHIVE SUCCEEDED · ${suffix}`;
      } else if (log.archiveFailed) {
        el.ipaStatusPill.classList.add("fail");
        el.ipaStatusIcon.textContent = "✕";
        el.ipaStatusText.textContent = "ARCHIVE FAILED · 请看日志";
      } else {
        el.ipaStatusPill.classList.add("neutral");
        el.ipaStatusIcon.textContent = "!";
        el.ipaStatusText.textContent = "未命中 SUCCEEDED 标记";
      }
    } else {
      el.ipaStatusPill.classList.add("neutral");
      el.ipaStatusIcon.textContent = "●";
      el.ipaStatusText.textContent = "本地 _ipa 待拉取";
      el.ipaStatusPill.title = "d:\\Gemini\\RecallGlass\\_ipa 尚未拉取产物";
    }

    const targetRun = getPrimaryPullTarget(data);
    el.pullPrimaryBtn.disabled = state.isPulling || !targetRun;
    if (state.isPulling) {
      el.pullSpinner.classList.remove("hidden");
      el.pullPrimaryLabel.textContent = "拉取校验中...";
    } else {
      el.pullSpinner.classList.add("hidden");
      el.pullPrimaryLabel.textContent = "一键拉取 IPA";
    }

    const hasLog = Boolean(ipa && ipa.files && ipa.files.archiveLog && ipa.files.archiveLog.exists);
    el.viewLogBtn.disabled = !hasLog;
    el.openGithubBtn.disabled = !(data.selectedRun && data.selectedRun.htmlUrl);
  }

  function renderAll(data) {
    state.data = data;
    if (data.serverTime) {
      const sMs = Date.parse(data.serverTime);
      if (!Number.isNaN(sMs)) state.clockOffsetMs = sMs - Date.now();
    }

    syncWorkflowSelect(data.workflows, data.activeWorkflowId, data.defaultWorkflowId);
    checkCompletions(data.runs, data.targetWorkflowPath);

    const sel = data.selectedRun;
    if (sel && !state.selectedRunId) state.selectedRunId = sel.id;

    renderProgress(sel);
    renderTaskList(data.runs, sel ? sel.id : null);
    renderFooter(data);
  }

  function scheduleNextPoll() {
    if (state.pollTimer) clearTimeout(state.pollTimer);
    const hasActive = state.data && Array.isArray(state.data.runs) && state.data.runs.some(r => r.isActive);
    state.pollTimer = setTimeout(() => fetchState(false), hasActive ? 3000 : 12000);
  }

  async function fetchState(force = false) {
    if (state.isLoading && !force) return;
    state.isLoading = true;
    el.refreshBtn.classList.add("spinning");

    try {
      const qs = new URLSearchParams();
      if (state.workflowId) qs.set("workflowId", state.workflowId);
      if (state.selectedRunId) qs.set("selectedRunId", String(state.selectedRunId));
      if (force) qs.set("force", "1");
      const data = await apiGet(`/api/state?${qs.toString()}`);
      renderAll(data);
    } catch (err) {
      showToast(`同步失败：${err.message}`, "err");
    } finally {
      state.isLoading = false;
      el.refreshBtn.classList.remove("spinning");
      scheduleNextPoll();
    }
  }

  async function triggerPull(run) {
    if (!run || state.isPulling) return;
    state.isPulling = true;
    renderFooter(state.data);
    renderTaskList(state.data ? state.data.runs : [], state.selectedRunId);

    try {
      const res = await apiPost(`/api/runs/${run.id}/pull`, {
        runNumber: run.runNumber,
        headSha: run.headSha,
        version: run.version
      });
      if (state.data) {
        state.data.pullState = res.pullState;
        renderFooter(state.data);
      }
      startPullPoll();
    } catch (err) {
      state.isPulling = false;
      showToast(`拉取失败：${err.message}`, "err");
      if (state.data) renderFooter(state.data);
    }
  }

  function startPullPoll() {
    if (state.pullPollTimer) clearInterval(state.pullPollTimer);
    state.pullPollTimer = setInterval(async () => {
      try {
        const res = await apiGet("/api/pull-status");
        if (state.data) {
          state.data.pullState = res.pullState;
          if (res.ipaStatus) state.data.ipaStatus = res.ipaStatus;
          renderFooter(state.data);
        }
        const p = res.pullState;
        if (!p || p.status !== "running") {
          clearInterval(state.pullPollTimer);
          state.pullPollTimer = null;
          state.isPulling = false;

          if (p && p.status === "success") {
            playChime(true);
            showToast(`Run #${p.runNumber} 拉取完成 · ** ARCHIVE SUCCEEDED **`, "ok");
          } else if (p && p.status === "warning") {
            showToast(p.message || "拉取存在告警，请查看 archive.log", "err");
          } else if (p && p.status === "error") {
            showToast(`拉取失败：${p.error || p.message}`, "err");
          }
          fetchState(true);
        }
      } catch (err) {
        clearInterval(state.pullPollTimer);
        state.pullPollTimer = null;
        state.isPulling = false;
        showToast(`状态轮询出错：${err.message}`, "err");
      }
    }, 400);
  }

  async function openLogModal() {
    el.logModal.classList.remove("hidden");
    el.logModalContent.textContent = "正在读取 archive.log...";
    el.logSearchInput.value = "";
    try {
      const res = await apiGet("/api/ipa-log?tail=400");
      state.lastLogText = res.content || "";
      el.logModalChip.className = "modal-verify-chip";
      if (res.archiveSucceeded) {
        el.logModalChip.classList.add("ok");
        el.logModalChip.textContent = "✓ ARCHIVE SUCCEEDED";
      } else if (res.archiveFailed) {
        el.logModalChip.classList.add("fail");
        el.logModalChip.textContent = "✕ ARCHIVE FAILED";
      } else {
        el.logModalChip.textContent = `${res.totalLines} 行`;
      }
      el.logModalContent.textContent = state.lastLogText || "(日志为空)";
      el.logModalContent.scrollTop = el.logModalContent.scrollHeight;
    } catch (err) {
      el.logModalContent.textContent = `读取失败：${err.message}`;
    }
  }

  function updateAutoPullUI() {
    el.autoPullBtn.classList.toggle("active", state.autoPull);
    el.autoPullBtn.setAttribute("aria-pressed", state.autoPull ? "true" : "false");
  }

  function updateSoundUI() {
    el.soundBtn.classList.toggle("is-muted", !state.soundEnabled);
    el.soundBtn.title = state.soundEnabled ? "完成提示音：已开启（点击静音）" : "完成提示音：已静音（点击开启）";
  }

  function wireEvents() {
    updateAutoPullUI();
    updateSoundUI();

    el.workflowSelect.addEventListener("change", () => {
      state.workflowId = el.workflowSelect.value;
      state.selectedRunId = null;
      localStorage.setItem(LS.workflow, state.workflowId);
      fetchState(true);
    });

    el.refreshBtn.addEventListener("click", () => fetchState(true));

    el.soundBtn.addEventListener("click", () => {
      state.soundEnabled = !state.soundEnabled;
      localStorage.setItem(LS.sound, state.soundEnabled ? "1" : "0");
      updateSoundUI();
      if (state.soundEnabled) playChime(true);
      showToast(state.soundEnabled ? "已开启完成提示音" : "已静音提示音");
    });

    el.openGithubBtn.addEventListener("click", () => {
      const url = state.data && state.data.selectedRun && state.data.selectedRun.htmlUrl;
      if (url) apiPost("/api/open-url", { url }).catch(() => {});
    });

    el.shutdownBtn.addEventListener("click", async () => {
      if (!confirm("关闭后台监控服务？")) return;
      try {
        await apiPost("/api/shutdown");
        if (state.pollTimer) clearTimeout(state.pollTimer);
        if (state.tickTimer) clearInterval(state.tickTimer);
        showToast("后台监控服务已停止，可直接关闭窗口", "ok");
      } catch (err) {
        showToast(`退出失败：${err.message}`, "err");
      }
    });

    el.stepsToggleBtn.addEventListener("click", () => {
      state.stepsOpen = !state.stepsOpen;
      el.stepsDrawer.classList.toggle("hidden", !state.stepsOpen);
      el.stepsCaret.classList.toggle("open", state.stepsOpen);
      if (state.stepsOpen && state.data && state.data.selectedRun) {
        renderStepsDrawer(state.data.selectedRun);
      }
    });

    el.taskList.addEventListener("click", evt => {
      const pullBtn = evt.target.closest("[data-pull-run]");
      if (pullBtn) {
        evt.stopPropagation();
        const id = Number(pullBtn.getAttribute("data-pull-run"));
        const run = state.data && Array.isArray(state.data.runs)
          ? state.data.runs.find(r => r.id === id)
          : null;
        if (run) triggerPull(run);
        return;
      }

      const row = evt.target.closest(".task-row[data-run-id]");
      if (!row) return;
      const id = Number(row.getAttribute("data-run-id"));
      if (!id || id === state.selectedRunId) return;
      state.selectedRunId = id;
      fetchState(false);
    });

    el.pullPrimaryBtn.addEventListener("click", () => {
      const target = getPrimaryPullTarget(state.data);
      if (target) triggerPull(target);
    });

    el.openIpaBtn.addEventListener("click", () => {
      apiPost("/api/open-ipa-dir").catch(err => showToast(err.message, "err"));
    });

    el.viewLogBtn.addEventListener("click", openLogModal);

    el.autoPullBtn.addEventListener("click", () => {
      state.autoPull = !state.autoPull;
      localStorage.setItem(LS.autoPull, state.autoPull ? "1" : "0");
      updateAutoPullUI();
      showToast(state.autoPull ? "已开启：构建成功后自动拉取 IPA" : "已关闭自动拉取（手动一键拉取）");
    });

    el.closeLogModalBtn.addEventListener("click", () => el.logModal.classList.add("hidden"));
    el.logModal.addEventListener("click", evt => {
      if (evt.target === el.logModal) el.logModal.classList.add("hidden");
    });

    el.logSearchInput.addEventListener("input", () => {
      const q = el.logSearchInput.value.trim().toLowerCase();
      if (!q) {
        el.logModalContent.textContent = state.lastLogText;
        return;
      }
      const lines = state.lastLogText.split(/\r?\n/).filter(l => l.toLowerCase().includes(q));
      el.logModalContent.textContent = lines.length ? lines.join("\n") : `(未匹配 "${el.logSearchInput.value.trim()}")`;
    });

    document.addEventListener("keydown", evt => {
      if (evt.key === "Escape" && !el.logModal.classList.contains("hidden")) {
        el.logModal.classList.add("hidden");
      } else if ((evt.key === "r" || evt.key === "R") && document.activeElement !== el.logSearchInput) {
        fetchState(true);
      }
    });

    state.tickTimer = setInterval(() => {
      if (!state.data) return;
      if (state.data.selectedRun && state.data.selectedRun.isActive) {
        updateLiveNumbers(state.data.selectedRun);
        if (state.stepsOpen) renderStepsDrawer(state.data.selectedRun);
      }
      if (Array.isArray(state.data.runs) && state.data.runs.some(r => r.isActive)) {
        renderTaskList(state.data.runs, state.selectedRunId);
      }
    }, 1000);
  }

  wireEvents();
  fetchState(true);
})();
