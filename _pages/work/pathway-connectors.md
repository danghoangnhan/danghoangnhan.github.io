---
layout: case-study
project: pathway-connectors
title: "Case study: SQL Server and RabbitMQ connectors for Pathway"
description: "How I added Microsoft SQL Server and RabbitMQ Streams connectors to Pathway's Rust engine, with Python APIs, integration tests and examples, and got both merged upstream."
lang: en
locale: en_US
ref: case-study-pathway-connectors
permalink: /work/pathway-connectors/
---

## The problem

[Pathway](https://github.com/pathwaycom/pathway) is an open-source framework for processing data streams: you describe a pipeline in Python, and a Rust engine keeps its results up to date as new data arrives. A pipeline is only as useful as the systems it can read from and write to, and two common ones were missing.

- **Microsoft SQL Server.** Many companies keep their operational data in SQL Server, but Pathway had no way to read changes out of it or write results back. I opened [an issue](https://github.com/pathwaycom/pathway/issues/204) proposing a connector, then wrote it.
- **RabbitMQ.** A RabbitMQ connector was already on the maintainers' own roadmap, as [an open issue](https://github.com/pathwaycom/pathway/issues/163) waiting for someone to build it.

## What I built

Both connectors live in Pathway's Rust engine, with a thin Python API on top, so they behave like the connectors Pathway already ships: the same static and streaming modes, and the same schemas.

**SQL Server** ([pathway#205](https://github.com/pathwaycom/pathway/pull/205)), available as `pw.io.mssql`:

- It talks to SQL Server through a pure-Rust client, so it needs no ODBC driver installed on the machine. That keeps deployment to a plain Linux container simple.
- Reading works in two modes. The simple mode polls the table and compares it with the previous snapshot, which works on any SQL Server edition. The streaming mode follows SQL Server's Change Data Capture, so inserts, updates and deletes arrive as they happen, without rereading the table.
- Writing also works in two modes: a full history of every change, or a table that always holds the current state, kept up to date with upserts on a primary key.
- It maps SQL Server's column types onto Pathway's, including missing (NULL) values.
- It comes with an integration test suite run against a real SQL Server in Docker, and an example project that runs end to end.

**RabbitMQ** ([pathway#207](https://github.com/pathwaycom/pathway/pull/207)), available as `pw.io.rabbitmq`:

- It reads from and writes to RabbitMQ Streams natively from the Rust engine.
- It handles JSON, plain-text and raw messages, TLS connections, message keys and metadata, and can read with several readers in parallel. A `simple_read` shortcut covers the common case in a few lines.
- It comes with integration tests and a complete example pipeline: a producer publishes messages, Pathway reads, validates, transforms and joins them, and writes the enriched result to PostgreSQL.

## Review and merge

Both pull requests went through review by a Pathway maintainer. For the SQL Server connector, the maintainer called the implementation solid and planned to integrate it. Before it could reach the main line it needed two things that can only be done inside the company: a place in their internal test framework, which runs regularly and alerts the team when something breaks, and its own licensing scope. So it was merged into a dedicated branch, where the maintainer completed that work.

The RabbitMQ pull request first had merge conflicts with the latest main branch. I resolved them and got every CI check passing. Given the size of the change, the maintainers again merged it in two steps: first into a separate branch for their internal test runner, then into the main line once it was stable.

## The outcome

Both pull requests were merged, and both connectors now ship in Pathway's public releases, listed in its changelog as new connectors. Anyone using Pathway can now stream data out of SQL Server and RabbitMQ, and back into SQL Server, without writing their own integration. The maintainers have kept improving both connectors in later releases, which is what you want to see happen to code you hand over.

## What this means for your project

This is the kind of data-pipeline work I do for Clients: connecting the systems you already run to the pipeline you need, in the language the pipeline is written in, with tests that run against the real service and examples your team can start from. It is also how I work on someone else's codebase: I follow its existing conventions and answer review, and I hand over code its maintainers are happy to own.
