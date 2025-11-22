# Producer / Consumer Problem

This repository contains a simple implementation of the classic Producer–Consumer (bounded-buffer) problem as part of a systems programming / operating systems lab , created by Khaled Bishr and Mazen Azhary.

The code demonstrates inter-thread/process synchronization to coordinate producers (which generate items) and consumers (which process items) while avoiding race conditions and ensuring correct buffer access and preventing memory leakage scenarios.

## Goals

- Demonstrate synchronization primitives (mutexes/condition variables or semaphores) to solve the bounded-buffer problem.
- Show correct coordination of producers and consumers so that no items are lost or processed twice and no buffer overflow or consumption of empty buffers occur.

## Enviroment Setup

Tested on Linux with g++ (GNU C++). If you don't have `make`, you can compile using the `g++` commands shown below.

## Build

To build both programs, run:

```bash
make
```

If you prefer to compile manually (fallback):

```bash
g++ -std=c++11 -pthread -o producer producer.cpp
g++ -std=c++11 -pthread -o consumer consumer.cpp
```

Note: The exact compile flags depend on the synchronization APIs used in the source; the `Makefile` included in this repository is the recommended way to build.

## Run / Usage

This project contains two programs: a producer and a consumer. Typical usage is to run them in separate terminals to observe their interaction.

Terminal 1 (start consumer):

```bash
./consumer <buffer_size>
```

Terminal 2 (start producer):

```bash
./producer <commodity_name> <mean_price> <standard_deviation> <sleepInterval> <buffer_size>
```

You may also run multiple producers and consumers at once to test concurrency. Example:

```bash
./producer &
./producer &
./consumer &
./consumer &
wait
```

If the programs accept command-line arguments (e.g., number of items, buffer size), the `--help` flag or running without arguments may print usage information. If not, check the source files (`producer.cpp`, `consumer.cpp`) for configurable parameters.

## Expected behavior

- Producers generate items and place them into a shared bounded buffer.
- Consumers remove items from the buffer and process them.
- Access to the buffer is synchronized so producers block (or wait) when the buffer is full and consumers block when it is empty.

Logging or console output should show the order of production and consumption events.

## Testing ideas

- Run with multiple producers and consumers to check for race conditions.
- Stress-test with many items to expose concurrency issues.
- Add sleep/delay calls in producers/consumers to simulate different production/consumption rates.
- Try killing consumer process and see how producers react

## Authors
- Khaled Bishr
- Mazen Azhary

## Contact / Help

If you need the README to include more details (for example: command-line options, sample output, or diagrams of the buffer state), Contact Us through our linkedin accounts 