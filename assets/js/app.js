// If you want to use Phoenix channels, run `mix help phx.gen.channel`
// to get started and then uncomment the line below.
// import "./user_socket.js"

// You can include dependencies in two ways.
//
// The simplest option is to put them in assets/vendor and
// import them using relative paths:
//
//     import "../vendor/some-package.js"
//
// Alternatively, you can `npm install some-package --prefix assets` and import
// them using a path starting with the package name:
//
//     import "some-package"
//
// If you have dependencies that try to import CSS, esbuild will generate a separate `app.css` file.
// To load it, simply add a second `<link>` to your `root.html.heex` file.

// Include phoenix_html to handle method=PUT/DELETE in forms and buttons.
import "phoenix_html"
// Establish Phoenix Socket and LiveView configuration.
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"
import {hooks as colocatedHooks} from "phoenix-colocated/agent_avatar"
import topbar from "../vendor/topbar"

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
const Hooks = {
  DragWindow: {
    mounted() {
      let dragging = false
      let moved = false
      let suppressClick = false
      let startX = 0
      let startY = 0
      let lastX = 0
      let lastY = 0

      this.el.addEventListener("pointerdown", event => {
        const dragSurface = event.target.closest(".robot, .session-count")
        if (event.button !== 0 || !dragSurface) return
        dragging = true
        moved = false
        startX = event.screenX
        startY = event.screenY
        lastX = event.screenX
        lastY = event.screenY
        try { this.el.setPointerCapture(event.pointerId) } catch (_) {}
      })

      this.el.addEventListener("pointermove", event => {
        if (!dragging) return

        if (!moved && Math.hypot(event.screenX - startX, event.screenY - startY) < 4) return

        if (!moved) {
          moved = true
          this.el.classList.add("is-dragging")
        }

        const dx = Math.round(event.screenX - lastX)
        const dy = Math.round(event.screenY - lastY)
        if (dx === 0 && dy === 0) return
        lastX = event.screenX
        lastY = event.screenY
        this.pushEvent("move-window", {dx, dy})
        event.preventDefault()
      })

      const stop = () => {
        if (moved) suppressClick = true
        dragging = false
        moved = false
        this.el.classList.remove("is-dragging")
      }

      this.el.addEventListener("click", event => {
        if (!suppressClick) return
        suppressClick = false
        event.preventDefault()
        event.stopImmediatePropagation()
      }, true)

      this.el.addEventListener("pointerup", stop)
      this.el.addEventListener("pointercancel", stop)
    }
  },
  BubbleVisibility: {
    mounted() {
      this.lastEventId = null
      this.visibilityTimer = null
      this.exitTimer = null
      this.syncVisibility()
    },
    updated() {
      this.syncVisibility()
    },
    destroyed() {
      clearTimeout(this.visibilityTimer)
      clearTimeout(this.exitTimer)
    },
    syncVisibility() {
      const eventId = this.el.dataset.eventId || "none"
      if (eventId === this.lastEventId) return
      this.lastEventId = eventId
      clearTimeout(this.visibilityTimer)
      clearTimeout(this.exitTimer)

      const visible = this.el.dataset.visible === "true"
      const sticky = this.el.dataset.sticky === "true"
      const bubble = this.el.querySelector(".speech-bubble")
      bubble?.classList.remove("is-exiting")
      this.pushEvent("bubble-visibility", {visible})

      if (visible && !sticky) {
        this.exitTimer = setTimeout(() => {
          this.el.querySelector(".speech-bubble")?.classList.add("is-exiting")
        }, 8000)

        this.visibilityTimer = setTimeout(() => {
          const currentBubble = this.el.querySelector(".speech-bubble")
          if (currentBubble?.dataset.autoAck === "true") {
            this.pushEvent("acknowledge-transient", {
              provider: currentBubble.dataset.provider,
              event_id: Number(currentBubble.dataset.eventId),
            })
          }
          this.pushEvent("bubble-visibility", {visible: false})
        }, 8400)
      }
    }
  },
  AnimatedBubble: {
    mounted() {
      this.focusTimer = null
      this.exitRequested = false
      this.onClick = event => {
        event.preventDefault()
        if (this.el.classList.contains("is-exiting")) return

        this.exitRequested = true
        this.el.classList.add("is-exiting")
        this.focusTimer = setTimeout(() => {
          this.pushEvent("focus", {provider: this.el.dataset.provider})
        }, 390)
      }
      this.el.addEventListener("click", this.onClick)
    },
    destroyed() {
      clearTimeout(this.focusTimer)
      this.el.removeEventListener("click", this.onClick)

      if (!this.exitRequested && !this.el.classList.contains("is-exiting")) {
        const host = document.querySelector(`.provider-${this.el.dataset.provider}`)
        if (!host) return

        const ghost = this.el.cloneNode(true)
        ghost.removeAttribute("id")
        ghost.removeAttribute("phx-hook")
        ghost.removeAttribute("data-phx-hook")
        ghost.classList.remove("is-sticky", "is-transient")
        ghost.classList.add("is-exiting", "bubble-exit-clone")
        host.appendChild(ghost)
        setTimeout(() => ghost.remove(), 420)
      }
    }
  }
}
const liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: {_csrf_token: csrfToken},
  hooks: {...colocatedHooks, ...Hooks},
})

// Show progress bar on live navigation and form submits
topbar.config({barColors: {0: "#29d"}, shadowColor: "rgba(0, 0, 0, .3)"})
window.addEventListener("phx:page-loading-start", _info => topbar.show(300))
window.addEventListener("phx:page-loading-stop", _info => topbar.hide())

// connect if there are any LiveViews on the page
liveSocket.connect()

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()
window.liveSocket = liveSocket

// The lines below enable quality of life phoenix_live_reload
// development features:
//
//     1. stream server logs to the browser console
//     2. click on elements to jump to their definitions in your code editor
//
if (process.env.NODE_ENV === "development") {
  window.addEventListener("phx:live_reload:attached", ({detail: reloader}) => {
    // Enable server log streaming to client.
    // Disable with reloader.disableServerLogs()
    reloader.enableServerLogs()

    // Open configured PLUG_EDITOR at file:line of the clicked element's HEEx component
    //
    //   * click with "c" key pressed to open at caller location
    //   * click with "d" key pressed to open at function component definition location
    let keyDown
    window.addEventListener("keydown", e => keyDown = e.key)
    window.addEventListener("keyup", e => keyDown = null)
    window.addEventListener("click", e => {
      if(keyDown === "c"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtCaller(e.target)
      } else if(keyDown === "d"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtDef(e.target)
      }
    }, true)

    window.liveReloader = reloader
  })
}
