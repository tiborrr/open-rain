// The moving parts of the home page: the umbrella that walks through the
// shower in the hero, and the rain above the colour scale.
// Plain JavaScript, no libraries; stores nothing and requests nothing.
(() => {
  const calm = matchMedia("(prefers-reduced-motion: reduce)").matches;
  const $ = (selector) => document.querySelector(selector);

  /** Rain on a canvas that fills [box]. [surface](x) says at which height a drop lands. */
  class Rain {
    constructor(box, surface, tick) {
      Object.assign(this, { box, surface, tick, rate: 0, moving: !calm, drops: [], splashes: [], seen: false, frame: 0 });
      this.canvas = document.createElement("canvas");
      this.canvas.className = "drops";
      this.canvas.setAttribute("aria-hidden", "true");
      box.prepend(this.canvas);
      this.pen = this.canvas.getContext("2d");
      this.step = this.step.bind(this);
      this.setColor();
      matchMedia("(prefers-color-scheme: dark)").addEventListener("change", () => { this.setColor(); this.draw(); });
      new ResizeObserver(() => this.resize()).observe(box);
      new IntersectionObserver((entries) => { this.seen = entries.at(-1).isIntersecting; this.wake(); }).observe(this.canvas);
    }

    setColor() { this.color = getComputedStyle(this.box).getPropertyValue("--rain"); }

    resize() {
      const scale = Math.min(devicePixelRatio || 1, 2);
      this.width = this.box.clientWidth;
      this.height = this.onresize(); // down to the lowest ground: a phone need not draw more
      this.canvas.style.height = `${this.height}px`;
      this.canvas.width = this.width * scale;
      this.canvas.height = this.height * scale;
      this.pen.setTransform(scale, 0, 0, scale, 0, 0);
      this.drops = [];
      this.refresh();
    }

    wake() {
      if (this.frame || !this.moving || !this.seen) return;
      this.last = performance.now();
      this.frame = requestAnimationFrame(this.step);
    }

    setMoving(moving) { this.moving = moving; this.wake(); }

    /** Shows the current state when nothing moves: a still picture of the rain. */
    refresh() {
      if (this.moving || !this.width) return;
      this.splashes = [];
      this.fill(true);
      this.draw();
    }

    // Ten times as much rain looks like about three times as many drops.
    wanted() { return this.rate < 0.1 ? 0 : Math.round(Math.min(this.width, 1600) * 0.075 * Math.sqrt(this.rate)); }

    fill(anywhere) {
      const wanted = this.wanted();
      if (anywhere) this.drops.length = Math.min(this.drops.length, wanted);
      while (this.drops.length < wanted) {
        const near = Math.random();
        this.drops.push({
          near, x: Math.random() * (this.width + 80), y: anywhere ? Math.random() * this.height : -Math.random() * this.height,
          speed: 520 + 480 * near, length: 9 + 13 * near + Math.min(this.rate, 30) * 0.4,
        });
      }
    }

    step(now) {
      this.frame = 0;
      if (!this.moving || !this.seen) return;
      const dt = Math.min((now - this.last) / 1000, 0.05);
      this.last = now;
      this.tick?.(dt);
      this.fill(false);
      let extra = this.drops.length - this.wanted();
      this.drops = this.drops.filter((drop) => {
        drop.y += drop.speed * dt;
        drop.x -= drop.speed * dt * 0.09;
        const ground = this.surface(drop.x);
        if (drop.y < ground) return true;
        // Only a drop that fell onto something splashes, not one that something moved over.
        if (drop.near > 0.35 && drop.y - ground < 60 && this.splashes.length < 240) this.splash(drop.x, ground, drop.near);
        if (extra-- > 0) return false;
        drop.x = Math.random() * (this.width + 80);
        drop.y = -Math.random() * 120;
        return true;
      });
      this.splashes = this.splashes.filter((s) => {
        s.x += s.vx * dt;
        s.y += s.vy * dt;
        s.vy += 620 * dt;
        return (s.life -= dt) > 0;
      });
      this.draw();
      this.wake();
    }

    splash(x, y, near) {
      for (const side of [-1, 1]) {
        this.splashes.push({ x, y: y - 1, vx: side * (20 + Math.random() * 55), vy: -(50 + Math.random() * 80) * near, life: 0.26 });
      }
    }

    draw() {
      const { pen } = this;
      pen.clearRect(0, 0, this.width, this.height);
      pen.strokeStyle = pen.fillStyle = this.color;
      pen.lineCap = "round";
      for (const { x, y, near, length } of this.drops) {
        if (y > this.surface(x)) continue;
        pen.globalAlpha = 0.14 + 0.3 * near;
        pen.lineWidth = 1 + near;
        pen.beginPath();
        pen.moveTo(x, y);
        pen.lineTo(x + length * 0.09, y - length);
        pen.stroke();
      }
      for (const { x, y, life } of this.splashes) {
        pen.globalAlpha = life * 2.6;
        pen.beginPath();
        pen.arc(x, y, 1.4, 0, 7);
        pen.fill();
      }
      pen.globalAlpha = 1;
    }
  }

  // The names of the intensities come from the scale further down the page.
  const levels = [...document.querySelectorAll(".levels li")].map((item) => ({
    item, from: parseFloat(item.querySelector("b").textContent.replace(",", ".")),
    name: item.querySelector("span").textContent, color: item.style.getPropertyValue("--c"),
  }));

  function hero() {
    const box = $(".hero"), chart = $(".rain"), slider = $("#moment"), umbrella = $(".umbrella");
    const button = $(".play"), time = $(".now time"), words = $(".now span"), phone = $(".phone");
    const rates = chart.dataset.rates.split(",").map(Number);
    const end = rates.length - 1, peak = rates.indexOf(Math.max(...rates));
    const [startHour, startMinute] = chart.dataset.start.split(":").map(Number);
    const RADIUS = 34;
    let minute = calm ? 32 : 8, walking = !calm;
    let base = 0, tall = 0, phoneBox = null, x = 0, top = 0, open = false, wet = "";

    const rain = new Rain(box, (at) => {
      const from = at - x, ground = phoneBox && at > phoneBox.left && at < phoneBox.right ? phoneBox.top : base;
      return open && Math.abs(from) < RADIUS ? Math.min(ground, top + RADIUS - Math.sqrt(RADIUS * RADIUS - from * from)) : ground;
    }, (dt) => {
      if (!walking) return;
      minute = (minute + dt * 6.5) % end;
      show();
    });

    rain.onresize = () => {
      const from = box.getBoundingClientRect(), to = phone.getBoundingClientRect();
      tall = chart.querySelector("svg").clientHeight;
      base = chart.offsetTop + tall;
      phoneBox = { left: to.left - from.left + 12, right: to.right - from.left - 12, top: to.top - from.top };
      if (phoneBox.top > base) phoneBox = null; // on a narrow screen it stands below the chart
      show();
      return base;
    };

    function show() {
      const i = Math.floor(minute), rate = rates[i] + (rates[Math.min(i + 1, end)] - rates[i]) * (minute - i);
      const height = 215 * Math.log10(1 + rate) * tall / 200; // as rain_curve() in build.py
      const level = levels.findLast((l) => rate >= l.from);
      x = minute / end * box.clientWidth;
      top = base - height - 74;
      open = Boolean(level);
      umbrella.style.transform = `translate(${x}px, ${-height}px)`;
      umbrella.classList.toggle("open", open);
      const wetter = (Math.round(rate / rates[peak] * 20) / 20).toString(); // not every frame: it restyles the whole hero
      if (wetter !== wet) box.style.setProperty("--wet", wet = wetter);
      rain.rate = rate;

      const clock = startHour * 60 + startMinute + Math.round(minute);
      const at = `${Math.floor(clock / 60)}:${String(clock % 60).padStart(2, "0")}`;
      const text = level ? level.name : minute < peak ? words.dataset.before : words.dataset.after;
      if (time.textContent === at && words.textContent === text) return;
      time.textContent = at;
      words.textContent = text;
      words.style.setProperty("--c", level ? level.color : "transparent");
      slider.value = minute;
      slider.setAttribute("aria-valuetext", `${at}, ${words.textContent}`);
    }

    function label() {
      button.classList.toggle("paused", !walking);
      button.setAttribute("aria-label", walking ? button.dataset.pause : button.dataset.play);
    }

    // Who takes the umbrella keeps it: it walks on only with the button.
    const take = () => { walking = false; label(); };
    slider.addEventListener("focus", take);
    const move = (to) => {
      take();
      minute = Math.max(0, Math.min(end, to));
      show();
      rain.refresh();
    };
    slider.addEventListener("input", () => move(Number(slider.value))); // the keyboard

    // Not the slider's own dragging: browsers differ in it, and it would take
    // the umbrella from who only scrolls past. A finger that goes up or down
    // scrolls the page (touch-action), and the browser then ends the drag.
    const grab = $(".grab");
    let from = null;
    const follow = (event) => move((event.clientX - box.getBoundingClientRect().left) / box.clientWidth * end);
    grab.addEventListener("pointerdown", (event) => {
      if (!event.isPrimary || event.button) return;
      from = event.clientX;
      grab.setPointerCapture(event.pointerId);
    });
    grab.addEventListener("pointermove", (event) => {
      if (!event.buttons) from = null; // let go outside the window
      if (from === null || (Math.abs(event.clientX - from) < 6 && walking)) return;
      follow(event);
    });
    grab.addEventListener("click", follow);
    for (const done of ["pointerup", "pointercancel"]) grab.addEventListener(done, () => { from = null; });
    button.addEventListener("click", () => {
      walking = !walking;
      rain.setMoving(walking);
      label();
    });
    label();
  }

  function scale() {
    const box = $(".intensity"), list = $(".levels");
    let ground = 0;
    const rain = new Rain(box, () => ground);
    // Onto the colours; on a narrow screen, where they are a list, past them, or
    // whoever taps one would not see the rain.
    rain.onresize = () => ground = matchMedia("(max-width: 860px)").matches ? box.clientHeight
      : list.getBoundingClientRect().top - box.getBoundingClientRect().top;
    const buttons = levels.map(({ item, from }) => {
      const button = document.createElement("button");
      button.type = "button";
      button.append(...item.childNodes);
      item.append(button);
      button.addEventListener("click", () => choose(button.getAttribute("aria-pressed") === "true" ? null : button, from));
      return button;
    });
    function choose(chosen, rate) {
      for (const button of buttons) button.setAttribute("aria-pressed", button === chosen);
      rain.rate = chosen ? rate : 0;
      rain.refresh();
    }
    choose(buttons[2], levels[2].from);
  }

  hero();
  scale();
})();
