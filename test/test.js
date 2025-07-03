#!/usr/bin/env node

/* jshint esversion: 8 */
/* jslint node:true */
/* global it, xit, describe, before, after, afterEach */

'use strict';

require('chromedriver');

const execSync = require('child_process').execSync,
    expect = require('expect.js'),
    fs = require('fs'),
    path = require('path'),
    { Builder, By, until } = require('selenium-webdriver'),
    { Options } = require('selenium-webdriver/chrome');

    if (!process.env.USERNAME || !process.env.PASSWORD) {
    console.log('USERNAME, PASSWORD env vars need to be set');
    process.exit(1);
}

describe('Application life cycle test', function () {
    this.timeout(0);

    const LOCATION = process.env.LOCATION || 'test';
    const EXEC_ARGS = { cwd: path.resolve(__dirname, '..'), stdio: 'inherit' };
    const TIMEOUT = parseInt(process.env.TIMEOUT, 10) || 50000;

    let browser, app;
    const adminUsername = 'admin';
    const adminEmail = 'admin@cloudron.local';
    const adminPassword = 'changeme123';
    const USERNAME = process.env.USERNAME;
    const PASSWORD = process.env.PASSWORD;

    before(function () {
        const chromeOptions = new Options().windowSize({ width: 1280, height: 1024 }).addArguments('--disable-gpu');
        if (process.env.CI) chromeOptions.addArguments('no-sandbox', 'disable-dev-shm-usage', 'headless');
        browser = new Builder().forBrowser('chrome').setChromeOptions(chromeOptions).build();
        if (!fs.existsSync('./screenshots')) fs.mkdirSync('./screenshots');
    });

    after(function () {
        browser.quit();
    });

    afterEach(async function () {
        if (!process.env.CI || !app) return;

        const currentUrl = await browser.getCurrentUrl();
        if (!currentUrl.includes(app.domain)) return;
        expect(this.currentTest.title).to.be.a('string');

        const screenshotData = await browser.takeScreenshot();
        fs.writeFileSync(`./screenshots/${new Date().getTime()}-${this.currentTest.title.replaceAll(' ', '_')}.png`, screenshotData, 'base64');
    });

    function sleep(millis) {
        return new Promise(resolve => setTimeout(resolve, millis));
    }

    function getAppInfo() {
        const inspect = JSON.parse(execSync('cloudron inspect'));
        app = inspect.apps.filter(function (a) { return a.location === LOCATION || a.location === LOCATION + '2'; })[0];
        expect(app).to.be.an('object');
    }

    async function waitForElement(elem) {
        await browser.wait(until.elementLocated(elem), TIMEOUT);
        await browser.wait(until.elementIsVisible(browser.findElement(elem)), TIMEOUT);
    }

    async function registerAdmin() {
        await browser.get(`https://${app.fqdn}/register`);
        await waitForElement(By.xpath('//input[@name="name"]'));
        await browser.findElement(By.xpath('//input[@name="name"]')).sendKeys(adminUsername);
        await browser.findElement(By.xpath('//input[@name="username"]')).sendKeys(adminUsername);
        await browser.findElement(By.xpath('//input[@name="email"]')).sendKeys(adminEmail);
        await browser.findElement(By.xpath('//input[@name="password"]')).sendKeys(adminPassword);
        await browser.findElement(By.xpath('//input[@name="confirm_password"]')).sendKeys(adminPassword);
        await browser.findElement(By.xpath('//button[@aria-label="Submit registration"]')).click();
        await browser.sleep(2000);
        await waitForElement(By.xpath('//button[@data-testid="login-button"]'));
    }

    async function login(email, password) {
        await browser.get(`https://${app.fqdn}/login`);
        await waitForElement(By.xpath('//button[@data-testid="login-button"]'));
        await browser.findElement(By.xpath('//input[@name="email"]')).sendKeys(email);
        await browser.findElement(By.xpath('//input[@name="password"]')).sendKeys(password);
        await browser.sleep(1000);
        await browser.findElement(By.xpath('//button[@data-testid="login-button"]')).click();
        await waitForElement(By.xpath('//button[@data-testid="nav-user"]'));
    }

    async function loginOIDC(username, password, alreadyAuthenticated = true) {
        await browser.manage().deleteAllCookies();
        await browser.get(`https://${app.fqdn}/login`);
        await browser.sleep(2000);

        await waitForElement(By.xpath('//a[@data-testid="openid"]'));
        await browser.findElement(By.xpath('//a[@data-testid="openid"]')).click();
        await browser.sleep(2000);

        if (!alreadyAuthenticated) {
            await waitForElement(By.id('inputUsername'));
            await browser.findElement(By.id('inputUsername')).sendKeys(username);
            await browser.findElement(By.id('inputPassword')).sendKeys(password);
            await browser.findElement(By.id('loginSubmitButton')).click();
        }
        await waitForElement(By.xpath('//button[@data-testid="nav-user"]'));
    }

    async function logout() {
        await waitForElement(By.xpath('//button[@data-testid="nav-user"]'));
        await browser.findElement(By.xpath('//button[@data-testid="nav-user"]')).click();

        await waitForElement(By.xpath('//div[@role="option" and contains(., "Log out")]'));
        await browser.findElement(By.xpath('//div[@role="option" and contains(., "Log out")]')).click();

        await browser.sleep(1000);

        await waitForElement(By.xpath('//button[@data-testid="login-button"]'));
    }

    xit('build app', function () { execSync('cloudron build', EXEC_ARGS); });

    it('install app (no sso)', async function () { execSync(`cloudron install --no-sso --location ${LOCATION}`, EXEC_ARGS); });

    it('can get app information', getAppInfo);
    it('can register admin', registerAdmin);
    it('can admin login', login.bind(null, adminEmail, adminPassword, true));
    it('can logout', logout);

    it('uninstall app', async function () {
        await browser.get('about:blank');
        execSync(`cloudron uninstall --app ${app.id}`, EXEC_ARGS);
    });

    it('install app (sso)', async function () { execSync(`cloudron install --location ${LOCATION}`, EXEC_ARGS); });

    it('can get app information', getAppInfo);
    it('can register admin', registerAdmin);
    it('can admin login', login.bind(null, adminEmail, adminPassword, true));
    it('can logout', logout);

    it('can login via OIDC', loginOIDC.bind(null, USERNAME, PASSWORD, false));
    it('can logout', logout);

    it('can restart app', async function () {
        execSync(`cloudron restart --app ${app.id}`, EXEC_ARGS);
    });

    it('can admin login', login.bind(null, adminEmail, adminPassword, false));
    it('can logout', logout);

    it('can login via OIDC', loginOIDC.bind(null, USERNAME, PASSWORD, true));
    it('can logout', logout);

    it('backup app', function () { execSync(`cloudron backup create --app ${app.id}`, EXEC_ARGS); });
    it('restore app', async function () {
        await browser.get('about:blank');
        const backups = JSON.parse(execSync(`cloudron backup list --raw --app ${app.id}`));
        execSync(`cloudron uninstall --app ${app.id}`, EXEC_ARGS);
        execSync(`cloudron install --location ${LOCATION}`, EXEC_ARGS);
        getAppInfo();
        execSync(`cloudron restore --backup ${backups[0].id} --app ${app.id}`, EXEC_ARGS);
    });

    it('can get app information', getAppInfo);

    it('can admin login', login.bind(null, adminEmail, adminPassword, false));
    it('can logout', logout);

    it('can login via OIDC', loginOIDC.bind(null, USERNAME, PASSWORD, true));
    it('can logout', logout);


    it('move to different location', async function () {
        await browser.get('about:blank');
        execSync(`cloudron configure --location ${LOCATION}2 --app ${app.id}`, EXEC_ARGS);
    });
    it('can get app information', getAppInfo);

    it('can admin login', login.bind(null, adminEmail, adminPassword, false));
    it('can logout', logout);

    it('can login via OIDC', loginOIDC.bind(null, USERNAME, PASSWORD, true));
    it('can logout', logout);

    it('uninstall app', async function () {
        await browser.get('about:blank');
        execSync(`cloudron uninstall --app ${app.id}`, EXEC_ARGS);
    });

/*
    // test update
    it('can install app for update', async function () {
        execSync(`cloudron install --appstore-id ai.librechat.cloudronapp --location ${LOCATION}`, EXEC_ARGS);
    });

    it('can get app information', getAppInfo);

    it('can register admin', registerAdmin);
    it('can admin login', login.bind(null, adminEmail, adminPassword));
    it('can logout', logout);
    it('can login via OIDC', loginOIDC.bind(null, USERNAME, PASSWORD, true));
    it('can logout', logout);
    it('can update', function () { execSync(`cloudron update --app ${app.id}`, EXEC_ARGS); });

    it('can admin login', login.bind(null, adminEmail, adminPassword, false));
    it('can get the main page', getMainPage);
    it('can logout', logout);
    it('can login via OIDC', loginOIDC.bind(null, USERNAME, PASSWORD, true));
    it('can get the main page', getMainPage);
    it('can logout', logout);

    it('uninstall app', async function () {
        await browser.get('about:blank');
        execSync(`cloudron uninstall --app ${app.id}`, EXEC_ARGS);
    });
*/
});
