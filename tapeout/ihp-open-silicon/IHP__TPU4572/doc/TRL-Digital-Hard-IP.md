# Digital Hard IP Quality Assessment using TRL scale

**TPU4572 (Aurora-Nano-U), release v.1.0.0: TRL 5.** Evidence: `TPU4572-main/` (RTL, testbenches, synthesis, place and route, verification) and `release/v.1.0.0/`. Liberty and LEF views of the whole chip are not provided because it is a complete padded chip, not a block for integration; TRL 6 needs silicon.

---

## TRL 1-3 Not evaluated

## TRL3 - Experimental proof of concept

- [x] Is the IP functionality clearly described?
- [x] Have the potential applications of the IP been identified and described?
- [x] Are the IP requirements and specifications described (I/O description, Target technology, does it include a standard interface...)?
- [x] Has the RTL design been completed (Doesn't need to be synthesized)?
- [x] Has a complete behavioral simulation been performed?
- [x] Is a RTL model provided (doesn't need to be synthesizable)?
- [x] Are the behavioral testbenches provided?

## TRL4 - Component prototype

- [x] Has the design been synthesized?
- [x] Has a complete post-synthesis simulation been performed?
- [x] Is a post-synthesis model provided with all required files?
- [x] Are the post-synthesis testbenches provided?
- [x] Are the preliminary Power, Performance and Area (PPA) results provided?

## TRL5 - Subsystem designed and tested

- [x] Is the Place and Route stage performed successfully?
- [x] Are all the required files to instantiate the IP provided (LEF, netlist, .gds, liberty file .lib…)?
- [x] Are all the library dependencies stated?
- [x] Are the post-place&Route simulations performed and the testbenches provided?
- [x] Are there clear instructions to use and integrate the hard IP?

## TRL6 - Functional (Alpha) prototype

- [ ] Is the silicon fabricated and demonstrated on a development board or other platform?
- [ ] Are the functional tests reported?
- [ ] Have the key performance metrics been measured in silicon (Power, timing…)?
- [ ] Is the IP characterized under voltage, temperature and process conditions?

## TRL7 - Field demonstration prototype

- [ ] Is the silicon fabricated and demonstrated on a development board or other platform?
- [ ] Are the functional tests reported?
- [ ] Have the key performance metrics been measured in silicon (Power, timing…)?
- [ ] Is the IP characterized under voltage, temperature and process conditions?

## TRL8 - Beta prototype (commercial ready system)

- [ ] Has the IP been deployed in an end-use product?
- [ ] Has the IP been tested in a pilot production run or customer field trial?
- [ ] Has the IP passed the industry standard compliance certification testing?

## TRL9 - Commercial application

- [ ] Has this IP been in product production? Is the hard IP integrated in any commercial IC?
- [ ] Are the IP authors providing support for bug fixing or enhancement requests?
- [ ] Does the IP documentation include any training materials?
