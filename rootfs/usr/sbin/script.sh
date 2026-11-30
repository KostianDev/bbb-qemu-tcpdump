#!/bin/sh
# Capture 60 s of traffic on the loopback interface into a pcap file.
# BusyBox 1.31: timeout SECS PROG (the old "-t SECS" option was removed in 1.30)
ifconfig lo up
timeout 60 tcpdump -i lo -w tcpdump_out.pcap
