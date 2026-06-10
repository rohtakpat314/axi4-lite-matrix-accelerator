const size = 4;
const defaultA = [
  1, 0, 0, 0,
  0, 1, 0, 0,
  0, 0, 1, 0,
  0, 0, 0, 1
];
const defaultB = [
  1, 2, 3, 4,
  5, 6, 7, 8,
  9, 10, 11, 12,
  13, 14, 15, 16
];

const matrixA = document.querySelector("#matrixA");
const matrixB = document.querySelector("#matrixB");
const matrixC = document.querySelector("#matrixC");
const systolicGrid = document.querySelector("#systolicGrid");
const runBtn = document.querySelector("#runBtn");
const identityBtn = document.querySelector("#identityBtn");
const patternBtn = document.querySelector("#patternBtn");
const busyLed = document.querySelector("#busyLed");
const doneLed = document.querySelector("#doneLed");
const statusWord = document.querySelector("#statusWord");
const bus = document.querySelector(".bus");
const steps = Array.from(document.querySelectorAll(".step"));
const mapRows = Array.from(document.querySelectorAll(".map-row"));
const memRows = Array.from(document.querySelectorAll(".mem-row"));
const storyTitle = document.querySelector("#storyTitle");
const storyText = document.querySelector("#storyText");
const detailsBtn = document.querySelector("#detailsBtn");
const prevStepBtn = document.querySelector("#prevStepBtn");
const nextStepBtn = document.querySelector("#nextStepBtn");
let currentStep = 0;
let busTimer;
let peTimer;

const story = [
  {
    title: "Doing this in the CPU is merely inefficient, lol",
    text: "A 4x4 matrix multiply works fine in software, but it repeats the same load, multiply, and add pattern over and over."
  },
  {
    title: "The CPU sends the matrices",
    text: "The CPU writes Matrix A and Matrix B like normal memory stores. The address decoder routes those stores to the helper."
  },
  {
    title: "The CPU starts the helper",
    text: "One control write starts the multiply. After that, the accelerator owns the little 4x4 job."
  },
  {
    title: "The helper does the repeated part",
    text: "The grid steps through k = 0, 1, 2, and 3. Each cell collects the partial products for one output value."
  },
  {
    title: "The CPU reads the answer",
    text: "When the done bit is set, the CPU reads Matrix C back from the result registers."
  }
];

function makeInput(value, index, matrixName) {
  const input = document.createElement("input");
  input.type = "number";
  input.value = value;
  input.dataset.index = index;
  input.dataset.matrix = matrixName;
  input.setAttribute("aria-label", `${matrixName} word ${index}`);
  input.addEventListener("input", () => {
    input.classList.remove("edited");
    void input.offsetWidth;
    input.classList.add("edited");
  });
  return input;
}

function renderInputs(container, values, matrixName) {
  container.replaceChildren();
  values.forEach((value, index) => container.appendChild(makeInput(value, index, matrixName)));
}

function renderResult(values) {
  matrixC.replaceChildren();
  values.forEach((value) => {
    const cell = document.createElement("div");
    cell.className = "cell";
    cell.textContent = value;
    matrixC.appendChild(cell);
  });
}

function renderSystolic() {
  systolicGrid.replaceChildren();
  for (let i = 0; i < size * size; i += 1) {
    const pe = document.createElement("div");
    pe.className = "pe";
    pe.textContent = `PE${Math.floor(i / size)}${i % size}`;
    systolicGrid.appendChild(pe);
  }
}

function readMatrix(container) {
  return Array.from(container.querySelectorAll("input")).map((input) => Number(input.value || 0));
}

function multiply(a, b) {
  const c = Array(size * size).fill(0);
  for (let i = 0; i < size; i += 1) {
    for (let j = 0; j < size; j += 1) {
      let acc = 0;
      for (let k = 0; k < size; k += 1) {
        acc += a[i * size + k] * b[k * size + j];
      }
      c[i * size + j] = acc >>> 0;
    }
  }
  return c;
}

function setStep(index) {
  currentStep = Math.max(0, Math.min(story.length - 1, index));
  steps.forEach((step, stepIndex) => step.classList.toggle("current", stepIndex === currentStep));
  mapRows.forEach((row, rowIndex) => row.classList.toggle("active", rowIndex === Math.min(currentStep, mapRows.length - 1)));
  highlightMemory(currentStep);
  if ([1, 2, 4].includes(currentStep)) {
    pulseBus();
  } else {
    stopBus();
  }
  storyTitle.textContent = story[currentStep].title;
  storyText.textContent = story[currentStep].text;
  storyTitle.classList.remove("bump");
  storyText.classList.remove("bump");
  void storyTitle.offsetWidth;
  storyTitle.classList.add("bump");
  storyText.classList.add("bump");
  prevStepBtn.disabled = currentStep === 0;
  nextStepBtn.disabled = currentStep === story.length - 1;
}

function highlightMemory(step) {
  const activeByStep = [
    ["data"],
    ["a", "b"],
    ["control"],
    ["status"],
    ["result"]
  ];
  const active = activeByStep[step] || [];
  memRows.forEach((row) => row.classList.toggle("active", active.includes(row.dataset.mem)));
}

function pulseBus(duration = 950) {
  window.clearTimeout(busTimer);
  bus.classList.add("active");
  busTimer = window.setTimeout(stopBus, duration);
}

function stopBus() {
  window.clearTimeout(busTimer);
  bus.classList.remove("active");
}

function pingPe(index, duration = 520) {
  const peCells = Array.from(document.querySelectorAll(".pe"));
  peCells.forEach((pe, peIndex) => pe.classList.toggle("ping", peIndex === index));
  window.clearTimeout(peTimer);
  peTimer = window.setTimeout(() => {
    peCells.forEach((pe) => pe.classList.remove("ping"));
  }, duration);
}

function setBusy(isBusy) {
  busyLed.classList.toggle("busy-on", isBusy);
  doneLed.classList.toggle("on", !isBusy);
  statusWord.textContent = isBusy ? "0x00000001" : "0x00000002";
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function animateRun() {
  runBtn.disabled = true;
  setBusy(true);
  document.querySelectorAll(".cell").forEach((cell) => cell.classList.remove("changed"));

  for (let step = 0; step < steps.length - 1; step += 1) {
    setStep(step);
    await sleep(420);
  }

  const peCells = Array.from(document.querySelectorAll(".pe"));
  for (let k = 0; k < size; k += 1) {
    setStep(3);
    pingPe(k * size + k, 340);
    peCells.forEach((pe, index) => pe.classList.toggle("hot", index % size === k || Math.floor(index / size) === k));
    await sleep(360);
  }
  peCells.forEach((pe) => pe.classList.remove("hot"));

  const c = multiply(readMatrix(matrixA), readMatrix(matrixB));
  renderResult(c);
  document.querySelectorAll(".cell").forEach((cell, index) => {
    setTimeout(() => cell.classList.add("changed"), index * 35);
  });

  setBusy(false);
  setStep(4);
  runBtn.disabled = false;
}

identityBtn.addEventListener("click", () => renderInputs(matrixA, defaultA, "Matrix A"));
patternBtn.addEventListener("click", () => renderInputs(matrixB, defaultB, "Matrix B"));
runBtn.addEventListener("click", animateRun);
prevStepBtn.addEventListener("click", () => setStep(currentStep - 1));
nextStepBtn.addEventListener("click", () => setStep(currentStep + 1));
steps.forEach((step) => {
  step.addEventListener("click", () => setStep(Number(step.dataset.step)));
});
detailsBtn.addEventListener("click", () => {
  document.body.classList.toggle("show-details");
  detailsBtn.textContent = document.body.classList.contains("show-details")
    ? "Hide hardware details"
    : "Show hardware details";
});

renderInputs(matrixA, defaultA, "Matrix A");
renderInputs(matrixB, defaultB, "Matrix B");
renderResult(multiply(defaultA, defaultB));
renderSystolic();
setBusy(false);
setStep(0);
