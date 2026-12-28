// VERUJI Web CBT Proctoring Engine (getUserMedia + MediaPipe FaceLandmarker + Anti-Cheat)
(function () {
  let stream = null;
  let videoEl = null;
  let sampleCanvas = null;
  let sampleCtx = null;
  let landmarker = null;
  let loadingPromise = null;
  let running = false;
  let examAntiCheatActive = false;
  let lastViolationEvent = null;
  let lastVideoTime = -1;

  let latestTelemetry = {
    ready: false,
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

  async function ensureLandmarker() {
    if (landmarker) return landmarker;
    if (loadingPromise) return loadingPromise;
    loadingPromise = (async () => {
      const vision = await import(
        'https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@0.10.14/+esm'
      );
      const fileset = await vision.FilesetResolver.forVisionTasks(
        'https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@0.10.14/wasm'
      );
      landmarker = await vision.FaceLandmarker.createFromOptions(fileset, {
        baseOptions: {
          modelAssetPath:
            'https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task',
          delegate: 'GPU',
        },
        outputFaceBlendshapes: true,
        outputFacialTransformationMatrixes: true,
        runningMode: 'VIDEO',
        numFaces: 3,
      });
      return landmarker;
    })().catch(async () => {
      // Fallback CPU delegate jika GPU WebGL tidak tersedia (mis. beberapa iOS lama)
      const vision = await import(
        'https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@0.10.14/+esm'
      );
      const fileset = await vision.FilesetResolver.forVisionTasks(
        'https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@0.10.14/wasm'
      );
      landmarker = await vision.FaceLandmarker.createFromOptions(fileset, {
        baseOptions: {
          modelAssetPath:
            'https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task',
          delegate: 'CPU',
        },
        outputFaceBlendshapes: true,
        outputFacialTransformationMatrixes: true,
        runningMode: 'VIDEO',
        numFaces: 3,
      });
      return landmarker;
    });
    return loadingPromise;
  }

  function extractEulerFromMatrix(m) {
    // 4x4 column-major or row-major rotation matrix -> approximate yaw/pitch/roll in degrees
    if (!m || m.length < 16) return { yaw: 0, pitch: 0, roll: 0 };
    const r00 = m[0], r01 = m[1], r02 = m[2];
    const r10 = m[4], r11 = m[5], r12 = m[6];
    const r20 = m[8], r21 = m[9], r22 = m[10];
    const sy = Math.sqrt(r00 * r00 + r10 * r10);
    const pitch = Math.atan2(-r20, sy) * (180 / Math.PI);
    const yaw = Math.atan2(r02, r22) * (180 / Math.PI);
    const roll = Math.atan2(r10, r00) * (180 / Math.PI);
    return { yaw: yaw, pitch: pitch, roll: roll };
  }

  function checkCameraObstructed(faceCount) {
    if (!videoEl || videoEl.readyState < 2) return false;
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
    if (!running || !videoEl || videoEl.readyState < 2 || !landmarker) return;
    if (videoEl.currentTime === lastVideoTime) return;
    lastVideoTime = videoEl.currentTime;

    try {
      const result = landmarker.detectForVideo(videoEl, performance.now());
      const faces = result.faceLandmarks || [];
      const count = faces.length;
      const obstructed = checkCameraObstructed(count);

      if (count === 0) {
        latestTelemetry = {
          ...latestTelemetry,
          ready: true,
          faceCount: 0,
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
        centerX >= 0.22 && centerX <= 0.78 && centerY >= 0.16 && centerY <= 0.84;

      // Landmark indices (MediaPipe 478 mesh):
      // Left eye outer/inner: 33/133 -> midpoint, Right eye: 263/362, Nose tip: 1, Mouth left: 61, right: 291
      const leftEye = lm[33];
      const rightEye = lm[263];
      const nose = lm[1];
      const leftMouth = lm[61];
      const rightMouth = lm[291];

      let yaw = 0, pitch = 0, roll = 0;
      const mats = result.facialTransformationMatrixes || [];
      if (mats.length > 0 && mats[0].data) {
        const euler = extractEulerFromMatrix(mats[0].data);
        yaw = euler.yaw;
        pitch = euler.pitch;
        roll = euler.roll;
      } else if (leftEye && rightEye && nose) {
        const eyeMidX = (leftEye.x + rightEye.x) / 2;
        const eyeDistX = Math.max(0.01, Math.abs(rightEye.x - leftEye.x));
        yaw = ((nose.x - eyeMidX) / eyeDistX) * 45;
        const eyeMidY = (leftEye.y + rightEye.y) / 2;
        pitch = ((nose.y - eyeMidY) / boxH - 0.30) * 60;
      }

      let leftEyeOpen = 1.0;
      let rightEyeOpen = 1.0;
      const shapes = result.faceBlendshapes || [];
      if (shapes.length > 0 && shapes[0].categories) {
        for (const c of shapes[0].categories) {
          if (c.categoryName === 'eyeBlinkLeft') leftEyeOpen = Math.max(0, 1 - c.score);
          if (c.categoryName === 'eyeBlinkRight') rightEyeOpen = Math.max(0, 1 - c.score);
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
    const refWidth = Math.max(baselineWidth, window.screen ? window.screen.availWidth : 0);
    if (refWidth > 0 && window.innerWidth < refWidth * 0.72) {
      lastViolationEvent =
        'Mode split-screen / layar terbagi terdeteksi saat ujian berlangsung.';
    }
  }

  document.addEventListener('visibilitychange', onVisibilityChange);
  window.addEventListener('blur', onWindowBlur);
  document.addEventListener('paste', onPaste);
  window.addEventListener('resize', onResize);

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
      latestTelemetry = { ...latestTelemetry, ready: false, error: null };

      if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
        latestTelemetry.error =
          'Browser ini tidak mendukung akses kamera. Gunakan Safari (iOS) atau Chrome HTTPS.';
        return JSON.stringify({ ok: false, error: latestTelemetry.error });
      }

      try {
        if (!stream) {
          stream = await navigator.mediaDevices.getUserMedia({
            video: {
              facingMode: 'user',
              width: { ideal: 640 },
              height: { ideal: 480 },
            },
            audio: false,
          });
        }

        if (!videoEl) {
          videoEl = document.createElement('video');
          videoEl.setAttribute('playsinline', 'true');
          videoEl.setAttribute('autoplay', 'true');
          videoEl.muted = true;
          videoEl.style.width = '100%';
          videoEl.style.height = '100%';
          videoEl.style.objectFit = 'cover';
          videoEl.style.transform = 'scaleX(-1)';
          videoEl.style.borderRadius = 'inherit';
        }
        videoEl.srcObject = stream;
        await videoEl.play();

        await ensureLandmarker();
        running = true;
        latestTelemetry.ready = true;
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
      if (!videoEl) {
        videoEl = document.createElement('video');
        videoEl.setAttribute('playsinline', 'true');
        videoEl.setAttribute('autoplay', 'true');
        videoEl.muted = true;
        videoEl.style.width = '100%';
        videoEl.style.height = '100%';
        videoEl.style.objectFit = 'cover';
        videoEl.style.transform = 'scaleX(-1)';
      }
      return videoEl;
    },

    pollTelemetry() {
      if (running) detectFrame();
      const violation = lastViolationEvent;
      lastViolationEvent = null;
      return JSON.stringify({
        ...latestTelemetry,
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
