// Corps 3D de l'app : chaque muscle coloré selon ses séries de travail par semaine. Adapté de public/js/muscle-map.js
// du site : ici seule la scène est dessinée, la liste, la période et la légende sont en SwiftUI.
// Swift appelle FonteBody.setData(...) et FonteBody.select(...) ; un muscle touché part vers Swift (message "body").
import * as THREE from '/vendor/three/three.module.js';
import { GLTFLoader } from './vendor/loaders/GLTFLoader.js';

// Régions du modèle anatomique (models/muscles.glb, voir models/LICENSE.md) pour chaque muscle de l'app.
const REGIONS = {
    pectoraux: ['pec_major_upper', 'pec_major_lower', 'serratus_anterior'],
    epaules: ['anterior_delt', 'lateral_delt', 'posterior_delt', 'rotator_cuff'],
    biceps: ['biceps', 'brachialis'],
    triceps: ['triceps_long', 'triceps_lateral', 'triceps_medial'],
    avant_bras: ['brachioradialis', 'forearm_flexors', 'forearm_extensors', 'hand_muscles'],
    abdos: ['rectus_abdominis', 'obliques', 'transverse_abdominis'],
    dos: ['upper_lats', 'lower_lats', 'upper_traps', 'mid_traps', 'lower_traps', 'rhomboids', 'teres_major'],
    lombaires: ['erector_spinae'],
    fessiers: ['glute_max', 'glute_med'],
    quadriceps: ['rectus_femoris', 'vastus_group', 'hip_flexors', 'adductors'],
    ischios: ['lateral_hamstrings', 'medial_hamstrings'],
    mollets: ['gastrocnemius', 'soleus', 'tibialis_anterior', 'fibularis', 'foot_muscles'],
};
const MUSCLE_KEYS = Object.keys(REGIONS);
const KEY_OF = new Map(MUSCLE_KEYS.flatMap((key) => REGIONS[key].map((region) => [region, key])));
const CONTEXT = { body_context: '#c2c8d1', context_skin: '#c2c8d1', context_bone: '#d9dce1', context_tendon: '#cfd3d9' };
const NEUTRAL = new THREE.Color('#8c95a3');
// Mêmes paliers que le site (repère de 10 à 20 séries par semaine).
const STEPS = [
    { min: 21, color: '#f97316' },
    { min: 10, color: '#2563eb' },
    { min: 0.01, color: '#93c5fd' },
    { min: 0, color: '#8c95a3' },
];
const heat = (sets) => new THREE.Color((STEPS.find((s) => (sets || 0) >= s.min) ?? STEPS[3]).color);
const post = (message) => window.webkit?.messageHandlers?.body?.postMessage(message);

const status = document.getElementById('status');
const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true });
renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
renderer.outputColorSpace = THREE.SRGBColorSpace;
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.toneMappingExposure = 1.15;
document.body.prepend(renderer.domElement);

const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(26, 1, 0.1, 30);
scene.add(new THREE.HemisphereLight('#ffffff', '#1e293b', 1.0));
const key = new THREE.DirectionalLight('#ffffff', 2.4); key.position.set(2.5, 3.5, 4); scene.add(key);
const rim = new THREE.DirectionalLight('#93c5fd', 1.6); rim.position.set(-3, 2.5, -4); scene.add(rim);
const fill = new THREE.DirectionalLight('#dbeafe', 0.5); fill.position.set(-3, 1, 3); scene.add(fill);

const pivot = new THREE.Group();
scene.add(pivot);
const materials = new Map(MUSCLE_KEYS.map((k) => [k, new THREE.MeshStandardMaterial({ color: NEUTRAL.clone(), roughness: 0.48, metalness: 0.06, side: THREE.DoubleSide })]));
const pickable = [];
new GLTFLoader().load('/models/muscles.glb', (gltf) => {
    gltf.scene.traverse((object) => {
        if (!object.isMesh) return;
        let node = object;
        while (node && !KEY_OF.has(node.name) && !(node.name in CONTEXT)) node = node.parent;
        const name = node?.name ?? object.name;
        const k = KEY_OF.get(name);
        if (k) { object.material = materials.get(k); object.userData.muscle = k; pickable.push(object); }
        else object.material = new THREE.MeshStandardMaterial({ color: CONTEXT[name] ?? '#9aa3b0', roughness: 0.7, metalness: 0.02, side: THREE.DoubleSide });
    });
    pivot.add(gltf.scene);
    status.remove();
    post({ type: 'loaded' });
}, undefined, () => { status.textContent = 'Modèle 3D indisponible.'; });

// Ombre douce au sol.
const shadowCanvas = document.createElement('canvas');
shadowCanvas.width = shadowCanvas.height = 128;
const g = shadowCanvas.getContext('2d');
const gradient = g.createRadialGradient(64, 64, 4, 64, 64, 62);
gradient.addColorStop(0, 'rgba(0,0,0,.45)'); gradient.addColorStop(1, 'rgba(0,0,0,0)');
g.fillStyle = gradient; g.fillRect(0, 0, 128, 128);
const shadow = new THREE.Mesh(new THREE.PlaneGeometry(1.1, 0.7), new THREE.MeshBasicMaterial({ map: new THREE.CanvasTexture(shadowCanvas), transparent: true, depthWrite: false }));
shadow.rotation.x = -Math.PI / 2; shadow.position.y = -0.915;
pivot.add(shadow);

let yaw = 0.5, pitch = 0.06, distance = 4.35, auto = true, goal = null, drag = null, selected = null;
const targets = new Map();

const place = () => {
    camera.position.set(0, Math.sin(pitch) * distance, Math.cos(pitch) * distance);
    camera.lookAt(0, -0.06, 0);
    pivot.rotation.y = yaw;
};
const resize = () => {
    const width = window.innerWidth || 300, height = window.innerHeight || 420;
    renderer.setSize(width, height, false);
    camera.aspect = width / height;
    camera.fov = width / height < 0.75 ? 30 : 26;
    camera.updateProjectionMatrix();
};
window.addEventListener('resize', resize);

const highlight = () => {
    for (const [k, material] of materials) {
        material.emissive.set(k === selected ? '#ffffff' : '#000000');
        material.emissiveIntensity = k === selected ? 0.25 : 0;
    }
};

// Glisser fait tourner le corps, toucher choisit un muscle.
const ray = new THREE.Raycaster();
const pick = (event) => {
    const rect = renderer.domElement.getBoundingClientRect();
    ray.setFromCamera(new THREE.Vector2(((event.clientX - rect.left) / rect.width) * 2 - 1, -((event.clientY - rect.top) / rect.height) * 2 + 1), camera);
    return ray.intersectObjects(pickable, false)[0]?.object.userData.muscle ?? null;
};
const canvas = renderer.domElement;
canvas.addEventListener('pointerdown', (event) => { drag = { x: event.clientX, y: event.clientY, yaw, moved: false }; canvas.setPointerCapture(event.pointerId); });
canvas.addEventListener('pointermove', (event) => {
    if (!drag) return;
    const dx = event.clientX - drag.x, dy = event.clientY - drag.y;
    if (Math.abs(dx) + Math.abs(dy) > 4) { drag.moved = true; auto = false; goal = null; }
    yaw = drag.yaw + dx * 0.011;
});
canvas.addEventListener('pointerup', (event) => {
    if (drag && !drag.moved) {
        const k = pick(event);
        selected = k === selected ? null : k;
        auto = false;
        highlight();
        post({ type: 'pick', key: selected });
    }
    drag = null;
});
canvas.addEventListener('pointercancel', () => { drag = null; });

window.FonteBody = {
    // muscles : [{ key, perWeek }]
    setData(muscles) {
        const data = new Map(muscles.map((m) => [m.key, m.perWeek]));
        for (const k of MUSCLE_KEYS) targets.set(k, heat(data.get(k) ?? 0));
    },
    // Tourne le corps vers le muscle choisi dans la liste (de dos pour les muscles du dos).
    select(k, back) {
        selected = k || null;
        if (selected) { auto = false; goal = back ? Math.PI + 0.45 : 0.45; }
        highlight();
    },
};

const still = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
let last = performance.now();
const tick = (time) => {
    requestAnimationFrame(tick);
    const dt = Math.min(0.05, (time - last) / 1000);
    last = time;
    if (document.hidden) return;
    if (auto && !drag && !still) yaw += dt * 0.35;
    if (goal !== null) {
        const delta = Math.atan2(Math.sin(goal - yaw), Math.cos(goal - yaw));
        yaw += delta * Math.min(1, dt * 5);
        if (Math.abs(delta) < 0.01) goal = null;
    }
    for (const [k, material] of materials) material.color.lerp(targets.get(k) ?? NEUTRAL, Math.min(1, dt * 4));
    place();
    renderer.render(scene, camera);
};
resize();
requestAnimationFrame(tick);
post({ type: 'ready' });
