// SPDX-License-Identifier: GPL-3.0-only
// The kawarp pipeline (@kawarp/core 1.2.0, MIT, Copyright (c) 2026 Better Lyrics)
// driven the way Radiant Lyrics drives it (meowarex/TidalLuna-Plugins,
// backdrop.ts, GPL-3.0), with Radiant Lyrics' default settings.
// See LICENSES/MIT-kawarp.txt and LICENSES/GPL-3.0.txt.
import QtQuick

Item {
    id: root

    property url source: ""
    property bool playing: true

    // Radiant Lyrics defaults, in kawarp units.
    readonly property int blurSize: 128
    readonly property real warpIntensity: 1.0     // backdropWarp 100
    readonly property real speed: 1.75            // backdropSpeed 175
    readonly property real saturation: 1.25      // backdropSaturation 125
    readonly property real dithering: 0.015      // backdropDithering 15
    readonly property real contrast: 1.25        // backdropContrast 125
    readonly property real canvasOpacity: 0.75   // backdropOpacity 75
    readonly property real darken: 80            // backdropDarken
    readonly property real transitionMs: 3000    // coverTransitionSecs 3
    readonly property vector3d tintColor: Qt.vector3d(0.157, 0.157, 0.235)
    readonly property real tintIntensity: 0.15
    readonly property real rampSeconds: 1.8
    // Not Radiant Lyrics values: a soft ceiling on relative luminance, so that bright covers stay dark.
    readonly property real lumaKnee: 0.02
    readonly property real lumaCeil: 0.03

    // The black box behind Radiant's canvas.
    Rectangle { anchors.fill: parent; color: "black" }

    // ── Cover chains: tint, then kawase blur at 128x128 ─────────────────────
    component BlurPass: ShaderEffect {
        property var source
        property real offset
        readonly property vector2d resolution: Qt.vector2d(root.blurSize, root.blurSize)
        width: root.blurSize
        height: root.blurSize
        fragmentShader: Qt.resolvedUrl("shaders/kawarp-blur.frag.qsb")
    }

    component Stage: ShaderEffectSource {
        width: root.blurSize
        height: root.blurSize
        textureSize: Qt.size(root.blurSize, root.blurSize)
        format: ShaderEffectSource.RGBA16F
        hideSource: true
        smooth: true
        visible: false
    }

    component Chain: Item {
        id: chain
        property url url: ""
        readonly property bool ready: cover.status === Image.Ready
        readonly property var output: s6
        width: root.blurSize
        height: root.blurSize

        Image {
            id: cover
            source: chain.url
            asynchronous: true
            cache: false
            visible: false
        }
        ShaderEffect {
            id: tint
            property var source: cover
            property vector3d tintColor: root.tintColor
            property real tintIntensity: root.tintIntensity
            width: root.blurSize
            height: root.blurSize
            fragmentShader: Qt.resolvedUrl("shaders/kawarp-tint.frag.qsb")
        }
        Stage { id: s0; sourceItem: tint }
        BlurPass { id: b1; source: s0; offset: 0.5 }
        Stage { id: s1; sourceItem: b1 }
        BlurPass { id: b2; source: s1; offset: 1.5 }
        Stage { id: s2; sourceItem: b2 }
        BlurPass { id: b3; source: s2; offset: 2.5 }
        Stage { id: s3; sourceItem: b3 }
        BlurPass { id: b4; source: s3; offset: 3.5 }
        Stage { id: s4; sourceItem: b4 }
        BlurPass { id: b5; source: s4; offset: 4.5 }
        Stage { id: s5; sourceItem: b5 }
        BlurPass { id: b6; source: s5; offset: 5.5 }
        Stage { id: s6; sourceItem: b6 }
    }

    Chain { id: chainA }
    Chain { id: chainB }

    property int current: 0          // 0 = A shows, 1 = B shows
    property bool hasImage: false
    readonly property var shown: current === 0 ? chainA : chainB
    readonly property var spare: current === 0 ? chainB : chainA

    onSourceChanged: follow()

    function follow() {
        if (source == "" || source == shown.url)
            return
        earlyEndsAt = 0
        load(source)
    }

    // Radiant's crossfadeTo(): ripple to the next cover ahead of `source`, done
    // at `endsAtMs` (epoch). `source` catches up when the track changes; if it
    // has not within 2 s of the end, the backdrop goes back to it.
    property real earlyEndsAt: 0
    function preempt(url, endsAtMs) {
        if (url == shown.url)
            return
        earlyEndsAt = endsAtMs
        load(url)
    }

    function load(url) {
        if (transitioning)
            finishTransition()
        if (spare.url == url && spare.ready)
            startTransition()
        else
            spare.url = url
    }

    Timer {
        id: landCheck
        onTriggered: root.follow()
    }

    Connections {
        target: chainA
        function onReadyChanged() { if (chainA.ready && root.spare === chainA) root.startTransition() }
    }
    Connections {
        target: chainB
        function onReadyChanged() { if (chainB.ready && root.spare === chainB) root.startTransition() }
    }

    // ── Cover change: Radiant's wave in place of kawarp's crossfade ──────────
    property bool transitioning: false
    property real transitionStart: 0
    property real transitionSpan: transitionMs
    property real amount: 0
    property real clock: 0
    property var fromChain: null

    // Like kawarp, the first cover also fades in, from the empty chain.
    function startTransition() {
        lum.measure(spare.url)
        hasImage = true
        fromChain = shown
        current = current === 0 ? 1 : 0
        transitionStart = Date.now()
        // backdrop.ts transitionMs(): what is left of the crossfade, at least 300 ms.
        const left = earlyEndsAt - transitionStart
        transitionSpan = earlyEndsAt > 0 && left > 0 ? Math.max(300, left) : transitionMs
        if (earlyEndsAt > 0) {
            landCheck.interval = transitionSpan + 2000
            landCheck.restart()
        }
        earlyEndsAt = 0
        amount = 0
        clock = 0
        transitioning = true
    }

    function finishTransition() {
        transitioning = false
        amount = 1
    }

    ShaderEffect {
        id: wave
        property var oldBlur: root.fromChain ? root.fromChain.output : root.shown.output
        property var newBlur: root.shown.output
        property real amount: root.amount
        property real clock: root.clock
        width: root.blurSize
        height: root.blurSize
        fragmentShader: Qt.resolvedUrl("shaders/kawarp-wave.frag.qsb")
    }
    ShaderEffectSource {
        id: waveOut
        sourceItem: wave
        width: root.blurSize
        height: root.blurSize
        textureSize: Qt.size(root.blurSize, root.blurSize)
        format: ShaderEffectSource.RGBA16F
        hideSource: true
        live: root.transitioning
        visible: false
    }

    // ── Auto-darken: mean luma of the cover at 16x16 ─────────────────────────
    property real coverLuminance: -1
    readonly property real brightnessTarget: {
        if (darken <= 0 || coverLuminance < 0)
            return 1
        const effective = coverLuminance * canvasOpacity
        const ceiling = 0.9 - (darken / 100) * (0.9 - 0.15)
        return effective > ceiling && effective > 0 ? Math.max(ceiling / effective, 0.15) : 1
    }
    property real brightness: brightnessTarget
    // The canvas has `transition: filter 800ms ease`.
    Behavior on brightness {
        NumberAnimation { duration: 800; easing.type: Easing.Bezier; easing.bezierCurve: [0.25, 0.1, 0.25, 1, 1, 1] }
    }

    // Has to stay visible to paint; the black box covers it.
    Canvas {
        id: lum
        z: -1
        width: 16
        height: 16
        property url pending: ""
        function measure(url) {
            pending = url
            if (isImageLoaded(url))
                requestPaint()
            else
                loadImage(url)
        }
        onImageLoaded: requestPaint()
        onPaint: {
            if (pending == "" || !isImageLoaded(pending))
                return
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, 16, 16)
            ctx.drawImage(pending, 0, 0, 16, 16)
            const data = ctx.getImageData(0, 0, 16, 16).data
            let sum = 0
            for (let i = 0; i < data.length; i += 4)
                sum += (0.2126 * data[i] + 0.7152 * data[i + 1] + 0.0722 * data[i + 2]) / 255
            root.coverLuminance = sum / (data.length / 4)
            unloadImage(pending)
        }
    }

    // ── Render loop: speed ramps to 0 over 1.8 s on pause ────────────────────
    property real shaderTime: 0
    property real speedFactor: 1

    FrameAnimation {
        running: root.hasImage && root.visible
                 && (root.playing || root.speedFactor > 0 || root.transitioning)
        onTriggered: {
            const dt = Math.min(frameTime, 0.1)
            const target = root.playing ? 1 : 0
            const step = dt / root.rampSeconds
            if (root.speedFactor < target)
                root.speedFactor = Math.min(target, root.speedFactor + step)
            else if (root.speedFactor > target)
                root.speedFactor = Math.max(target, root.speedFactor - step)
            root.shaderTime += dt * root.speed * root.speedFactor

            if (root.transitioning) {
                const elapsed = Date.now() - root.transitionStart
                root.clock = elapsed / 1000
                root.amount = Math.min(1, elapsed / root.transitionSpan)
                if (root.amount >= 1)
                    root.finishTransition()
            }
        }
    }

    ShaderEffect {
        anchors.fill: parent
        visible: root.hasImage
        property var source: root.transitioning ? waveOut : root.shown.output
        property vector2d resolution: Qt.vector2d(width, height)
        property real time: root.shaderTime
        property real intensity: root.warpIntensity
        property real saturation: root.saturation
        property real dithering: root.dithering
        property real contrast: root.contrast
        property real brightness: root.brightness
        property real canvasOpacity: root.canvasOpacity
        property real lumaKnee: root.lumaKnee
        property real lumaCeil: root.lumaCeil
        fragmentShader: Qt.resolvedUrl("shaders/kawarp-output.frag.qsb")
    }
}
