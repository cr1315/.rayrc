#!/usr/bin/env bash

showpath() {
    echo $PATH | sed -e 's/:/\n/g'
}

ip.public() {
    curl https://checkip.amazonaws.com
}


aws.publicip() {
    curl https://checkip.amazonaws.com
}

