;; A WebAssembly plug-in for Edit The Future (docs/DESIGN.md, 6.6), written by hand in WebAssembly
;; text. Plug-ins are usually built from C, Rust, Swift or Zig; this one shows the interface itself.
;;
;; Logistic growth: a population grows at `rate` a year until it nears `capacity`. A `cull` event
;; takes away a share of it, and the plug-in sends `Crowded` the step it passes 90% of capacity.
;;
;; Try it without the app:
;;   swift run etf-script Examples/plugins/growth.wat --through 2040-01-01
;; Save it as a plug-in the app can load, in the wasm folder of the app's Libraries folder:
;;   swift run etf-script Examples/plugins/growth.wat --save ~/Library/Application\ Support/Edit\ The\ Future/Libraries/wasm/growth.wasm
(module
  ;; The only import a plug-in may have: text for the app's log.
  (import "etf" "log" (func $log (param i32 i32)))

  (memory (export "memory") 1)

  ;; What the plug-in declares, as a script would (docs/DESIGN.md, 6.4): parameters, then state
  ;; and outputs, in the order the app lays them out in the buffer. `name`, `summary`, `slot` and
  ;; `shows` are how the model picker lists it.
  (data (i32.const 0)
    "{\"name\": \"Logistic growth (plug-in)\", \"summary\": \"Grows quickly, then levels off at a capacity\", "
    "\"slot\": \"Growth\", \"shows\": \"population\", \"every\": \"1 month\", \"timeunit\": \"year\", "
    "\"params\": [{\"name\": \"rate\", \"value\": 0.3, \"label\": \"Growth rate\", \"min\": 0, \"max\": 2, \"by\": 0.01, \"as\": \"percent\", \"fit\": true}, "
    "{\"name\": \"capacity\", \"value\": 10000, \"label\": \"Capacity\", \"min\": 0, \"fit\": true}], "
    "\"vars\": [{\"name\": \"population\", \"value\": 100, \"isInit\": true, \"label\": \"Population\"}, "
    "{\"name\": \"crowding\", \"value\": 0, \"as\": \"percent\"}], "
    "\"emits\": [\"Crowded\"], \"handlers\": [\"cull\"]}")
  ;; The event it sends.
  (data (i32.const 1024) "[{\"kind\": \"Crowded\", \"values\": {\"share\": 0.9}}]")
  (data (i32.const 1100) "A cull: down by a tenth")

  ;; The version of the interface it speaks.
  (func (export "etf_abi") (result i32) (i32.const 1))

  ;; Where the app writes each call's numbers. 4096 onwards is free here, and the app asks for room
  ;; for the state, inputs, time and events: a few hundred bytes for this model.
  (func (export "etf_buffer") (param $size i32) (result i32)
    (if (i32.gt_u (local.get $size) (i32.const 61440)) (then (unreachable)))
    (i32.const 4096))

  ;; Its description: the place (high 32 bits) and length (low 32 bits) of the JSON above.
  (func (export "etf_describe") (result i64)
    (i64.or (i64.shl (i64.const 0) (i64.const 32)) (i64.const 571)))

  (func (export "etf_emitted") (result i64)
    (i64.or (i64.shl (i64.const 1024) (i64.const 32)) (i64.const 47)))

  ;; One step. At $buffer: rate, capacity, population, crowding (f64s), then the inputs (none),
  ;; then 8 numbers of time (dt, in years here, is the 7th), then $events bytes of JSON.
  (func (export "etf_step") (param $buffer i32) (param $state i32) (param $inputs i32) (param $events i32) (result i32)
    (local $rate f64) (local $capacity f64) (local $population f64) (local $dt f64) (local $before f64)
    (local.set $rate (f64.load offset=0 (local.get $buffer)))
    (local.set $capacity (f64.load offset=8 (local.get $buffer)))
    (local.set $population (f64.load offset=16 (local.get $buffer)))
    ;; Time starts after the state and inputs: (4 + 0) numbers in, and dt is its 7th number.
    (local.set $dt (f64.load offset=80 (local.get $buffer)))
    (local.set $before (f64.div (local.get $population) (local.get $capacity)))

    ;; population += rate * population * (1 - population / capacity) * dt
    (local.set $population
      (f64.add (local.get $population)
        (f64.mul (f64.mul (f64.mul (local.get $rate) (local.get $population))
                          (f64.sub (f64.const 1) (f64.div (local.get $population) (local.get $capacity))))
                 (local.get $dt))))

    ;; Any event this step is a cull (it handles only `cull`): a tenth goes. A real plug-in would
    ;; read the JSON for the share.
    (if (i32.gt_u (local.get $events) (i32.const 0))
      (then
        (local.set $population (f64.mul (local.get $population) (f64.const 0.9)))
        (call $log (i32.const 1100) (i32.const 23))))

    (f64.store offset=16 (local.get $buffer) (local.get $population))
    (f64.store offset=24 (local.get $buffer) (f64.div (local.get $population) (local.get $capacity)))

    ;; Sends Crowded (1 event) the step it passes 90%.
    (if (result i32)
        (i32.and (f64.lt (local.get $before) (f64.const 0.9))
                 (f64.ge (f64.div (local.get $population) (local.get $capacity)) (f64.const 0.9)))
      (then (i32.const 1))
      (else (i32.const 0))))
)
