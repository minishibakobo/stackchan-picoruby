# picoruby-stackchan-feeling

`StackchanFeeling.choose(text)` returns which of the six faces (`neutral`, `smile`, `joy`,
`surprised`, `sad`, `angry`) goes with a short Japanese sentence, or `nil` when it is not sure.
The model is in the program: no network, no Apple Intelligence, no dynamic memory.

## The model

`model/faces.pik`, 132,510 bytes, 8-bit weights. Every run of one, two and three letters picks a row of
a table (4,096 rows of 32 numbers); the rows are added, go through 32 hidden values, and become one
probability per face. Below 0.697 the answer is `nil`; the limit was set on sentences left out of the
training, where nine of ten answers above it were right.

| 150 sentences left out of the training | |
|---|---|
| right when every sentence is answered | 80.0% |
| answered at the limit | 97 of 150 |
| right among those | 93 of 97 |

Those sentences and the training sentences have the same writer, so the numbers say little about real
talk with the robot.

## Where it comes from

- Sentences: 480 sentences and 132 patterns written by Claude for this model. No outside data set and no
  output of Apple's models is in them.
- Training: Ruby 4.1 with Torobi 0.2.1 over MLX, on the CPU of a Linux machine.
- The weights and the test sentences (`test-host/fixtures/feeling_sentences.tsv`) are under this repository's licence.

## Format

`PIK1`, labels, log2 of the rows, row width, hidden width (one byte each), byte count of the names, then
temperature, limit and three scales (32-bit floats), the names, the biases, and the weights, little-endian.
