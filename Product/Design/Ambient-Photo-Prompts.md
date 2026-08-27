# Ambient Photo Prompt Set

Mode: built-in OpenAI image generation (`imagegen` skill), one generation per distinct scene.

Common production spec:

- Use case: `photorealistic-natural`
- Asset type: iOS ambient-sound card background, landscape 3:2 crop
- Style: premium natural or documentary photography; optically realistic; restrained cinematic grading
- Composition: wide landscape with a visually quiet lower third for white app labels
- Mood: calm, sleep/focus appropriate
- Constraints: no text, logos, watermark, UI, people, trademarks, surreal elements, illustration or CGI appearance
- Avoid: oversaturation, fake glossy stock-photo polish and exaggerated weather or motion

Scene prompts:

1. Rain — realistic peaceful light rain seen through a bedroom window at blue hour; sharply rendered rain beads and fine streams on glass; softly blurred residential skyline with a few warm window lights.
2. Thunder — a realistic distant thunderstorm rolling over a broad mountain valley at dusk; layered rain curtains, deep storm clouds, distant ridgelines and one subtle faraway lightning glow within the clouds.
3. Ocean — realistic slow ocean waves arriving at a quiet natural shoreline during blue-gold twilight; low tide, wet reflective sand, layered gentle surf and fine sea mist.
4. Wind — realistic night wind moving through tall meadow grass at the edge of a pine forest; wind-bent grasses, dark trees, low hills and a cloud-streaked moonlit sky.
5. Summer Night — real summer woodland meadow at night beneath a deep-blue starry sky, with restrained fireflies, natural moonlight and clearly textured grasses.
6. Forest Stream — real gentle stream moving over small mossy stones in a shaded temperate forest, with credible water motion, ferns and natural moss.
7. Campfire — real small wood fire and glowing embers in a quiet forest clearing at night, with natural stone ring, warm firelight and no tents or people.
8. Forest Morning — real temperate woodland at first light, layered branches, soft morning mist, warm light and only tiny distant perched birds.
9. Fan — a realistic quiet bedroom corner with a classic unbranded white box fan running softly at night; linen curtain, pale wood floor and modest bedside lamp glow.
10. Train — realistic view from inside a quiet modern train carriage traveling at night; empty seat edge and large window with countryside lights moving gently outside and believable glass reflections.
11. Cabin — realistic peaceful airplane cabin window view during an overnight flight; oval window, wing above a dim cloud layer, deep blue predawn horizon and subtle cabin wall and seat edge.

The selected 1536×1024 outputs were converted to high-quality JPEGs. App-bundled derivatives are conservatively resized to 1280×853 at JPEG quality 85 and stored in the corresponding `Ambient*Photo.imageset` folders; the generated masters remain the visual source of record.
