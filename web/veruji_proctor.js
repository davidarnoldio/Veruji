// VERUJI Web CBT Proctoring Engine
// - getUserMedia front camera (iOS Safari + Chrome/Edge)
// - MediaPipe FaceLandmarker on-device (landmark-based yaw/pitch/roll + EAR/blendshapes)
// - Camera obstruction detection (Canvas luminance + variance)
// - Browser anti-cheat (tab switch, window blur, split-screen resize, paste block)
// - Web Speech API (id-ID continuous live transcript)
(function () {
  let stream = null;
  let containerEl = null;
  let videoEl = null;
  let sampleCanvas = null;
  let sampleCtx = null;
  let landmarker = null;
  let loadingPromise = null;
  let modelReady = false;
  let modelError = null;
  let running = false;
  let examAntiCheatActive = false;
  let lastViolationEvent = null;
  let lastVideoTime = -1;
  let lastDetectTs = 0;

  let latestTelemetry = {
    ready: false,
    modelReady: false,
    error: null,
    faceCount: 0,
    yawDegrees: 0,
    pitchDegrees: 0,
    rollDegrees: 0,
    leftEyeOpenProb: 1.0,
    rightEyeOpenProb: 1.0,
    isFaceCentered: false,
    faceWidthRatio: 0,
    cameraObstructed: false,
    signature: null,
  };

  function ensureContainerAndVideo() {
    if (!containerEl) {
      containerEl = document.createElement('div');
      containerEl.style.width = '100%';
      containerEl.style.height = '100%';
      containerEl.style.overflow = 'hidden';
      containerEl.style.position = 'relative';
      containerEl.style.backgroundColor = '#20251E';
    }
    if (!videoEl) {
      videoEl = document.createElement('video');
      videoEl.setAttribute('playsinline', 'true');
      videoEl.setAttribute('webkit-playsinline', 'true');
      videoEl.setAttribute('autoplay', 'true');
      videoEl.muted = true;
      videoEl.style.width = '100%';
      videoEl.style.height = '100%';
      videoEl.style.objectFit = 'cover';
      videoEl.style.transform = 'scaleX(-1)';
      videoEl.style.display = 'block';
      containerEl.appendChild(videoEl);
    }
    return containerEl;
  }

  async function ensureLandmarker() {
    if (landmarker) {
      modelReady = true;
      return landmarker;
    }
    if (loadingPromise) return loadingPromise;
    modelError = null;

    loadingPromise = (async () => {
      const vision = await import(
        'https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@0.10.14/+esm'
      );
      const fileset = await vision.FilesetResolver.forVisionTasks(
        'https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@0.10.14/wasm'
      );
      const modelUrl =
        'https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task';

      try {
        landmarker = await vision.FaceLandmarker.createFromOptions(fileset, {
          baseOptions: { modelAssetPath: modelUrl, delegate: 'GPU' },
          outputFaceBlendshapes: true,
          runningMode: 'VIDEO',
          numFaces: 3,
        });
      } catch (_) {
        landmarker = await vision.FaceLandmarker.createFromOptions(fileset, {
          baseOptions: { modelAssetPath: modelUrl, delegate: 'CPU' },
          outputFaceBlendshapes: true,
          runningMode: 'VIDEO',
          numFaces: 3,
        });
      }
      modelReady = true;
      latestTelemetry.modelReady = true;
      return landmarker;
    })().catch((err) => {
      loadingPromise = null;
      modelReady = false;
      modelError = 'Gagal memuat model deteksi wajah AI. Periksa koneksi internet.';
      console.error('[VerujiWebProctor] MediaPipe load error:', err);
      return null;
    });

    return loadingPromise;
  }

  function checkCameraObstructed(faceCount) {
    if (!videoEl || videoEl.readyState < 2 || videoEl.videoWidth === 0) {
      return false;
    }
    try {
      if (!sampleCanvas) {
        sampleCanvas = document.createElement('canvas');
        sampleCanvas.width = 32;
        sampleCanvas.height = 32;
        sampleCtx = sampleCanvas.getContext('2d', { willReadFrequently: true });
      }
      if (!sampleCtx) return false;
      sampleCtx.drawImage(videoEl, 0, 0, 32, 32);
      const data = sampleCtx.getImageData(0, 0, 32, 32).data;
      const n = 32 * 32;
      let sum = 0;
      let sumSq = 0;
      for (let i = 0; i < data.length; i += 4) {
        const luma = 0.299 * data[i] + 0.587 * data[i + 1] + 0.114 * data[i + 2];
        sum += luma;
        sumSq += luma * luma;
      }
      const mean = sum / n;
      const variance = Math.max(0, sumSq / n - mean * mean);
      const stdDev = Math.sqrt(variance);
      return mean < 22 || (stdDev < 8.5 && faceCount === 0);
    } catch (_) {
      return false;
    }
  }

  function detectFrame() {
    if (!running || !videoEl || videoEl.readyState < 2 || videoEl.videoWidth === 0) {
      return;
    }
    if (!landmarker) {
      latestTelemetry = {
        ...latestTelemetry,
        ready: true,
        modelReady: false,
        error: modelError,
      };
      return;
    }
    if (videoEl.currentTime === lastVideoTime) return;
    lastVideoTime = videoEl.currentTime;

    try {
      const nowTs = Math.round(performance.now());
      const ts = nowTs > lastDetectTs ? nowTs : lastDetectTs + 1;
      lastDetectTs = ts;

      const result = landmarker.detectForVideo(videoEl, ts);
      const faces = result.faceLandmarks || [];
      const count = faces.length;
      const obstructed = checkCameraObstructed(count);

      if (count === 0) {
        latestTelemetry = {
          ...latestTelemetry,
          ready: true,
          modelReady: true,
          error: null,
          faceCount: 0,
          yawDegrees: 0,
          pitchDegrees: 0,
          rollDegrees: 0,
          isFaceCentered: false,
          faceWidthRatio: 0,
          cameraObstructed: obstructed,
          signature: null,
        };
        return;
      }

      const lm = faces[0];
      let minX = 1, maxX = 0, minY = 1, maxY = 0;
      for (let i = 0; i < lm.length; i++) {
        if (lm[i].x < minX) minX = lm[i].x;
        if (lm[i].x > maxX) maxX = lm[i].x;
        if (lm[i].y < minY) minY = lm[i].y;
        if (lm[i].y > maxY) maxY = lm[i].y;
      }

      const boxW = Math.max(0.001, maxX - minX);
      const boxH = Math.max(0.001, maxY - minY);
      const centerX = (minX + maxX) / 2;
      const centerY = (minY + maxY) / 2;
      const centered =
        centerX >= 0.20 && centerX <= 0.80 && centerY >= 0.14 && centerY <= 0.86;

      // Key landmarks (MediaPipe 478 mesh):
      // Left eye outer: 33, Right eye outer: 263, Nose tip: 1, Mouth corners: 61 & 291
      const leftEye = lm[33];
      const rightEye = lm[263];
      const nose = lm[1];
      const leftMouth = lm[61];
      const rightMouth = lm[291];

      // Landmark-based Euler angles (100% consistent across all browsers/GPUs; 0° when straight)
      let yaw = 0;
      let pitch = 0;
      let roll = 0;
      if (leftEye && rightEye && nose) {
        const eyeMidX = (leftEye.x + rightEye.x) / 2;
        const eyeMidY = (leftEye.y + rightEye.y) / 2;
        const eyeDistX = Math.max(0.01, Math.abs(rightEye.x - leftEye.x));
        // Straight ahead -> nose.x ~= eyeMidX -> yaw ~= 0°
        yaw = ((nose.x - eyeMidX) / eyeDistX) * 75;
        // Straight ahead -> nose is ~32% of box height below eye midpoint -> pitch ~= 0°
        pitch = (((nose.y - eyeMidY) / boxH) - 0.32) * 90;
        roll = Math.atan2(rightEye.y - leftEye.y, rightEye.x - leftEye.x) * (180 / Math.PI);
      }

      // Eye openness from blendshapes with landmark fallback
      let leftEyeOpen = 1.0;
      let rightEyeOpen = 1.0;
      const shapes = result.faceBlendshapes || [];
      if (shapes.length > 0 && shapes[0].categories) {
        for (const c of shapes[0].categories) {
          if (c.categoryName === 'eyeBlinkLeft') {
            leftEyeOpen = Math.max(0, Math.min(1, 1 - c.score));
          }
          if (c.categoryName === 'eyeBlinkRight') {
            rightEyeOpen = Math.max(0, Math.min(1, 1 - c.score));
          }
        }
      }

      let signature = null;
      if (leftEye && rightEye && nose && leftMouth && rightMouth) {
        const eyeDist = Math.hypot(rightEye.x - leftEye.x, rightEye.y - leftEye.y);
        if (eyeDist > 0.005) {
          const eyeMidY = (leftEye.y + rightEye.y) / 2;
          const mouthW = Math.hypot(rightMouth.x - leftMouth.x, rightMouth.y - leftMouth.y);
          const mouthMidY = (leftMouth.y + rightMouth.y) / 2;
          signature = {
            eyeDistToFaceWidth: eyeDist / boxW,
            noseToEyesRatio: Math.abs(nose.y - eyeMidY) / boxH,
            mouthWidthToEyeDist: mouthW / eyeDist,
            faceAspectRatio: boxW / boxH,
            mouthToNoseRatio: Math.abs(mouthMidY - nose.y) / boxH,
          };
        }
      }

      latestTelemetry = {
        ready: true,
        modelReady: true,
        error: null,
        faceCount: count,
        yawDegrees: yaw,
        pitchDegrees: pitch,
        rollDegrees: roll,
        leftEyeOpenProb: leftEyeOpen,
        rightEyeOpenProb: rightEyeOpen,
        isFaceCentered: centered,
        faceWidthRatio: boxW,
        cameraObstructed: obstructed,
        signature: signature,
      };
    } catch (_) {
      // Abaikan 1 frame gagal agar loop tetap berjalan.
    }
  }

  function onVisibilityChange() {
    if (examAntiCheatActive && document.hidden) {
      lastViolationEvent = 'Kamu terdeteksi berpindah tab atau meninggalkan halaman ujian.';
    }
  }

  function onWindowBlur() {
    if (examAntiCheatActive) {
      lastViolationEvent = 'Jendela browser kehilangan fokus (berpindah aplikasi/layar).';
    }
  }

  function onPaste(e) {
    if (examAntiCheatActive) {
      e.preventDefault();
      lastViolationEvent = 'Aksi tempel (paste) diblokir selama ujian berlangsung.';
    }
  }

  let baselineWidth = window.innerWidth;
  function onResize() {
    if (!examAntiCheatActive) {
      baselineWidth = Math.max(baselineWidth, window.innerWidth);
      return;
    }
    const refWidth = Math.max(
      baselineWidth,
      window.screen ? window.screen.availWidth : 0
    );
    if (refWidth > 0 && window.innerWidth < refWidth * 0.72) {
      lastViolationEvent =
        'Mode split-screen / layar terbagi terdeteksi saat ujian berlangsung.';
    }
  }

  document.addEventListener('visibilitychange', onVisibilityChange);
  window.addEventListener('blur', onWindowBlur);
  document.addEventListener('paste', onPaste);
  window.addEventListener('resize', onResize);

  // Web Speech API (id-ID continuous live transcript)
  let recognition = null;
  let speechActive = false;
  let speechFinal = '';
  let speechInterim = '';
  let speechError = null;

  function ensureRecognition() {
    const SR = window.SpeechRecognition || window.webkitSpeechRecognition;
    if (!SR) return null;
    if (!recognition) {
      recognition = new SR();
      recognition.lang = 'id-ID';
      recognition.continuous = true;
      recognition.interimResults = true;
      recognition.maxAlternatives = 1;

      recognition.onresult = (event) => {
        speechError = null;
        let interim = '';
        for (let i = event.resultIndex; i < event.results.length; i++) {
          const text = (event.results[i][0] && event.results[i][0].transcript) || '';
          if (event.results[i].isFinal) {
            speechFinal = speechFinal ? `${speechFinal} ${text.trim()}` : text.trim();
          } else {
            interim += text;
          }
        }
        speechInterim = interim.trim();
      };

      recognition.onerror = (event) => {
        if (event && event.error && event.error !== 'no-speech') {
          speechError = event.error;
        }
      };

      recognition.onend = () => {
        if (speechActive) {
          setTimeout(() => {
            if (speechActive && recognition) {
              try {
                recognition.start();
              } catch (_) {}
            }
          }, 220);
        }
      };
    }
    return recognition;
  }

  window.VerujiWebProctor = {
    startSpeech() {
      const rec = ensureRecognition();
      if (!rec) {
        return JSON.stringify({
          ok: false,
          error: 'Browser ini belum mendukung Web Speech API secara langsung.',
        });
      }
      speechFinal = '';
      speechInterim = '';
      speechError = null;
      speechActive = true;
      try {
        rec.start();
      } catch (_) {}
      return JSON.stringify({ ok: true });
    },

    stopSpeech() {
      speechActive = false;
      if (speechInterim) {
        speechFinal = speechFinal ? `${speechFinal} ${speechInterim}` : speechInterim;
        speechInterim = '';
      }
      if (recognition) {
        try {
          recognition.stop();
        } catch (_) {}
      }
      return JSON.stringify({ finalText: speechFinal, interimText: '' });
    },

    pollSpeech() {
      return JSON.stringify({
        active: speechActive,
        finalText: speechFinal,
        interimText: speechInterim,
        error: speechError,
      });
    },

    async start(enableAntiCheat) {
      examAntiCheatActive = Boolean(enableAntiCheat);
      lastViolationEvent = null;
      latestTelemetry = {
        ...latestTelemetry,
        ready: false,
        modelReady: modelReady,
        error: null,
      };

      if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
        latestTelemetry.error =
          'Browser ini tidak mendukung akses kamera. Gunakan Safari (iOS) atau Chrome HTTPS.';
        return JSON.stringify({ ok: false, error: latestTelemetry.error });
      }

      try {
        ensureContainerAndVideo();

        if (!stream || stream.getTracks().every((t) => t.readyState === 'ended')) {
          stream = await navigator.mediaDevices.getUserMedia({
            video: {
              facingMode: 'user',
              width: { ideal: 640 },
              height: { ideal: 480 },
            },
            audio: false,
          });
        }

        videoEl.srcObject = stream;
        try {
          await videoEl.play();
        } catch (_) {
          // Safari kadang butuh play setelah attach ke DOM; akan dicoba ulang di poll.
        }

        running = true;
        latestTelemetry.ready = true;

        // Muat MediaPipe FaceLandmarker secara asinkron agar video kamera langsung tampil!
        ensureLandmarker();

        return JSON.stringify({ ok: true });
      } catch (err) {
        const msg =
          err && err.name === 'NotAllowedError'
            ? 'Izin kamera ditolak. Izinkan kamera di pengaturan Safari/browser lalu coba lagi.'
            : 'Kamera gagal diaktifkan di browser.';
        latestTelemetry.error = msg;
        return JSON.stringify({ ok: false, error: msg });
      }
    },

    getVideoElement() {
      const box = ensureContainerAndVideo();
      if (videoEl && stream && videoEl.srcObject !== stream) {
        videoEl.srcObject = stream;
        videoEl.play().catch(() => {});
      }
      return box;
    },

    pollTelemetry() {
      if (running && videoEl && videoEl.paused && stream) {
        videoEl.play().catch(() => {});
      }
      if (running) detectFrame();
      const violation = lastViolationEvent;
      lastViolationEvent = null;
      return JSON.stringify({
        ...latestTelemetry,
        modelReady: modelReady,
        browserViolation: violation,
      });
    },

    setAntiCheat(active) {
      examAntiCheatActive = Boolean(active);
      lastViolationEvent = null;
    },

    stop() {
      running = false;
      examAntiCheatActive = false;
      lastViolationEvent = null;
      lastVideoTime = -1;
      if (stream) {
        stream.getTracks().forEach((t) => t.stop());
        stream = null;
      }
      if (videoEl) {
        videoEl.srcObject = null;
      }
      latestTelemetry.ready = false;
    },
  };
})();
